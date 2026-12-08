# Production storage for SAML service providers

`AddInMemorySamlServiceProviders` is fine for development and demos. In production you usually want:

- SPs in a **database**, using Duende's EF Core configuration store or your own store, so you can add and change SPs without redeploying;
- **caching** of the store;
- an X.509 signing certificate from a secure store (Key Vault).

## Custom store

```csharp
using Duende.IdentityServer.Saml.Models;
using Duende.IdentityServer.Saml.Stores;

public class DbSamlServiceProviderStore(ConfigDbContext db) : ISamlServiceProviderStore
{
    public async Task<SamlServiceProvider?> FindByEntityIdAsync(string entityId)
    {
        var e = await db.SamlServiceProviders
            .Include(x => x.AcsEndpoints)
            .AsNoTracking()
            .SingleOrDefaultAsync(x => x.EntityId == entityId && x.Enabled);
        if (e is null) return null;

        return new SamlServiceProvider
        {
            EntityId = e.EntityId,
            DisplayName = e.DisplayName,
            AssertionConsumerServiceUrls = e.AcsEndpoints
                .Select(a => new SamlEndpoint { Location = a.Url, Binding = a.Binding }).ToList(),
            SigningCertificates = e.SigningCertBase64 is null ? [] :
                [X509CertificateLoader.LoadCertificate(Convert.FromBase64String(e.SigningCertBase64))],
            RequireSignedAuthnRequests = e.RequireSignedRequests,
        };
    }
}
```

## Registration with caching

IdentityServer's caching pattern is a cache decorator, as with `AddClientStoreCache`:

```csharp
builder.Services.AddIdentityServer(o =>
{
    o.Caching.ClientStoreExpiration = TimeSpan.FromMinutes(5);
})
    .AddSigningCredential(cert)
    .AddSaml()
    .AddSamlServiceProviderStore<DbSamlServiceProviderStore>()
    .AddInMemoryCaching();
```

If your version has no built-in cache decorator for SAML stores, write one:

```csharp
public class CachingSamlServiceProviderStore<T>(T inner, IMemoryCache cache) : ISamlServiceProviderStore
    where T : ISamlServiceProviderStore
{
    public Task<SamlServiceProvider?> FindByEntityIdAsync(string entityId) =>
        cache.GetOrCreateAsync($"samlsp:{entityId}", e =>
        {
            e.AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(5);
            return inner.FindByEntityIdAsync(entityId);
        });
}

builder.Services.AddScoped<DbSamlServiceProviderStore>();
builder.Services.AddScoped<ISamlServiceProviderStore, CachingSamlServiceProviderStore<DbSamlServiceProviderStore>>();
```

For multiple nodes, use `IDistributedCache` (Redis), or keep the expiration short, and invalidate the cache entry when an admin edits an SP.

## Production checklist

- Signing certificate from Key Vault, with a rollover plan.
- Data protection keys and operational data shared across nodes.
- Validate SP configuration (HTTPS ACS URLs, unique entity IDs) when it's saved.
- Enterprise license.
