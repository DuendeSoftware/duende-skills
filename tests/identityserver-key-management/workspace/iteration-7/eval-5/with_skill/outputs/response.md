# Migration from static keys to automatic key management, Phase 1

In Phase 1 you turn on automatic key management **and** keep registering your static key with `AddSigningCredential`. A static signing credential **takes precedence** over automatic keys. Tokens keep being signed with the Key Vault key, while automatic key management starts creating keys and announcing them in discovery (JWKS).

```csharp
// Program.cs
using Duende.IdentityServer.Models;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

var idsvrBuilder = builder.Services.AddIdentityServer(options =>
{
    // Phase 1: turn on automatic key management (keys are created and announced, but don't sign yet)
    options.KeyManagement.Enabled = true;
})
    .AddInMemoryClients(new List<Client>
    {
        new Client
        {
            ClientId = "web-app",
            ClientSecrets = { new Secret("secret".Sha256()) },
            AllowedGrantTypes = GrantTypes.Code,
            RedirectUris = { "https://localhost:5002/signin-oidc" },
            AllowedScopes = { "openid", "profile", "api1" }
        },
        new Client
        {
            ClientId = "machine-client",
            ClientSecrets = { new Secret("secret".Sha256()) },
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            AllowedScopes = { "api1" }
        }
    })
    .AddInMemoryApiScopes(new List<ApiScope>
    {
        new ApiScope("api1", "My API")
    })
    .AddInMemoryIdentityResources(new List<IdentityResource>
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    });

// The existing static key stays the ACTIVE signing credential (static takes precedence)
var staticKey = GetSigningKeyFromVault();
idsvrBuilder.AddSigningCredential(staticKey, SecurityAlgorithms.RsaSha256);

var app = builder.Build();

app.UseIdentityServer();

app.MapGet("/", () => "IdentityServer is running");

app.Run();
```

(`GetSigningKeyFromVault()` is your existing method. It returns the `X509Certificate2` or `SecurityKey` loaded from Azure Key Vault.)

## Before you deploy Phase 1

- Automatic keys need a store and Data Protection. For production or more than one instance, add `.AddOperationalStore(...)` (EF/SQL Server) or a shared `KeyPath`, plus shared Data Protection with `SetApplicationName(...)`.
- Automatic key management needs a license that includes it (Standard add-on, or Advanced). In v8, a missing entitlement throws at startup.

## Wait

Check JWKS. It should list the static key **and** the new automatic key. Wait until every client and API has refreshed its key cache: at least the longest JWKS cache time (often 24 hours), and ideally the `PropagationTime`.

## Next phases (for reference)

- **Phase 2:** remove `AddSigningCredential` and register the static key with `idsvrBuilder.AddValidationKey(staticKey, SecurityAlgorithms.RsaSha256)`. Automatic keys now sign. Wait until all tokens signed with the static key have expired.
- **Phase 3:** remove the static key completely.
