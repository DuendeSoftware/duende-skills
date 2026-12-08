# Production SAML service provider storage

`AddInMemorySamlServiceProviders` is for development only. For production you have two options:

1. **Recommended: the EF Core configuration store** (`Duende.IdentityServer.EntityFramework`). It stores SAML SPs next to clients and resources.
2. **A custom `ISamlServiceProviderStore`** if your SP data lives elsewhere (an existing DB, an API or a CMDB). Wrap it with the built-in HybridCache layer.

For multi-node deployments you also need the operational stores (`ISamlSigninStateStore`, `ISamlLogoutSessionStore`). `AddOperationalStore()` registers EF implementations of both.

## Option 1: EF Core

```csharp
builder.Services.AddIdentityServer()
    .AddEntityFrameworkConfigurationStore(o =>   // 8.1; use AddConfigurationStore() on 8.0
        o.ConfigureDbContext = b => b.UseSqlServer(connectionString))
    .AddOperationalStore(o =>
        o.ConfigureDbContext = b => b.UseSqlServer(connectionString))
    .AddSaml();
```
```bash
dotnet ef migrations add Update_DuendeIdentityServer_v8_0 -c ConfigurationDbContext
```

## Option 2: Custom store with caching

```csharp
using System.Runtime.CompilerServices;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Stores;

public class DbSamlServiceProviderStore(AppDbContext db) : ISamlServiceProviderStore
{
    public async Task<SamlServiceProvider?> FindByEntityIdAsync(string entityId, CancellationToken ct)
    {
        var row = await db.SamlSps.AsNoTracking()
            .Include(x => x.AcsUrls).Include(x => x.Scopes).Include(x => x.ClaimMappings)
            .SingleOrDefaultAsync(x => x.EntityId == entityId, ct);
        return row is null ? null : Map(row);
    }

    public async IAsyncEnumerable<SamlServiceProvider> GetAllSamlServiceProvidersAsync(
        [EnumeratorCancellation] CancellationToken ct)
    {
        await foreach (var row in db.SamlSps.AsNoTracking()
            .Include(x => x.AcsUrls).Include(x => x.Scopes).Include(x => x.ClaimMappings)
            .AsAsyncEnumerable().WithCancellation(ct))
        {
            yield return Map(row);
        }
    }

    private static SamlServiceProvider Map(SamlSpEntity e) => new()
    {
        EntityId = e.EntityId,
        DisplayName = e.DisplayName,
        Enabled = e.Enabled,
        AssertionConsumerServiceUrls = e.AcsUrls.Select(a => new IndexedEndpoint
        {
            Location = a.Url,
            Binding = SamlBinding.HttpPost,   // only HTTP-POST is valid for ACS
            Index = a.Index,
            IsDefault = a.IsDefault
        }).ToList(),
        SingleLogoutServiceUrls = e.SloUrl is null ? [] :
            [new SamlEndpointType { Location = e.SloUrl, Binding = SamlBinding.HttpRedirect }],
        AllowedScopes = e.Scopes.Select(s => s.Name).ToList(),  // required, identity resources
        ClaimMappings = e.ClaimMappings.ToDictionary(c => c.ClaimType, c => c.AttributeName),
        SigningBehavior = SamlSigningBehavior.SignResponse,
        RequireSignedAuthnRequests = e.RequireSignedAuthnRequests,
        Certificates = e.SigningCertBase64 is null ? [] :
        [
            new ServiceProviderCertificate
            {
                Certificate = X509CertificateLoader.LoadCertificate(Convert.FromBase64String(e.SigningCertBase64)),
                Use = KeyUse.Signing
            }
        ],
        AllowIdpInitiated = false
    };
}
```

Registration in Program.cs:

```csharp
builder.Services.AddDbContext<AppDbContext>(o => o.UseSqlServer(connectionString));

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
    options.Caching.SamlServiceProviderStoreExpiration = TimeSpan.FromMinutes(30); // default 15 min
})
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddSaml()
    // Registers the store and wraps it in a HybridCache-backed cache
    .AddSamlServiceProviderStoreCache<DbSamlServiceProviderStore>()
    .AddOperationalStore(o => o.ConfigureDbContext = b => b.UseSqlServer(connectionString));
```

(Use `.AddSamlServiceProviderStore<T>()` for a store without caching.) For a distributed cache across nodes, configure HybridCache with an L2 such as Redis (`AddStackExchangeRedisCache`).

## Validation
Every store is wrapped in `ValidatingSamlServiceProviderStore<T>`. If an SP has no EntityId, no HTTP-POST ACS URL, no `AllowedScopes`, or a non-positive lifetime, it is treated as **non-existent**. Check the logs if an SP "can't be found". Disabled SPs (`Enabled = false`) are rejected.

## Other production checks
- An X.509 signing cert with a private key (not `AddDeveloperSigningCredential`).
- Changes to SPs show up after the cache expires.
- Metadata is cached by SPs (`Metadata.CacheDuration`, 12h). Plan certificate rotation around that.
- Keep `AllowIdpInitiated` off unless you really need it, and never use `DoNotSign`.
