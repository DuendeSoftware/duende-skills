# Config.cs migrated to Duende IdentityServer

Your config already uses the IdentityServer4 v4 model (standalone `ApiScope`, and `ApiResource.Scopes` as strings), so it's compatible with Duende. The only required change is the namespace.

```csharp
using Duende.IdentityServer.Models;

namespace IdentityServerMigrationSample;

public static class Config
{
    public static IEnumerable<IdentityResource> IdentityResources =>
        new List<IdentityResource>
        {
            new IdentityResources.OpenId(),
            new IdentityResources.Profile()
        };

    public static IEnumerable<ApiScope> ApiScopes =>
        new List<ApiScope>
        {
            new ApiScope("api1", "My API")
        };

    public static IEnumerable<ApiResource> ApiResources =>
        new List<ApiResource>
        {
            new ApiResource("api1", "My API")
            {
                Scopes = { "api1" }
            }
        };

    public static IEnumerable<Client> Clients =>
        new List<Client>
        {
            new Client
            {
                ClientId = "m2m.client",
                AllowedGrantTypes = GrantTypes.ClientCredentials,
                ClientSecrets = { new Secret("secret".Sha256()) },
                AllowedScopes = { "api1" }
            },
            new Client
            {
                ClientId = "interactive.client",
                AllowedGrantTypes = GrantTypes.Code,
                RequirePkce = true,
                ClientSecrets = { new Secret("secret".Sha256()) },
                RedirectUris = { "https://localhost:5002/signin-oidc" },
                PostLogoutRedirectUris = { "https://localhost:5002/signout-callback-oidc" },
                AllowedScopes = { "openid", "profile", "api1" }
            }
        };
}
```

## What changed
- `using IdentityServer4.Models;` → `using Duende.IdentityServer.Models;`
- `using System.Collections.Generic;` removed (implicit usings on .NET 8/10), and the namespace is file-scoped. Both changes are optional.
- The types (`IdentityResource`, `IdentityResources.OpenId/Profile`, `ApiScope`, `ApiResource`, `Client`, `GrantTypes`, `Secret`, `Sha256()`) all exist in Duende with the same names and semantics.

## Compatibility notes
- Duende **v7** needs `net8.0` and `Duende.IdentityServer` 7.x. The latest v8 needs `net10.0` (8.1.*). This file is the same for both.
- `RequirePkce = true` is already the default in Duende. Keeping it is harmless.
- Optional hardening: `RequireDPoP`, `RequirePushedAuthorization`, and `ApiResource.RequireResourceIndicator` are now available (and backed by new EF columns if you use the config store).
- Replace the `"secret"` values with real secrets loaded from configuration in production.
- Licensing: you have **1 interactive** client (authorization code) and **1 non-interactive** client (client credentials). Use those counts to pick the license edition.
- Register the scopes as before: `.AddInMemoryIdentityResources(...)`, `.AddInMemoryApiScopes(...)`, `.AddInMemoryApiResources(...)`, `.AddInMemoryClients(...)`.
