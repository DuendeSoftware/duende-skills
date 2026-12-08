# Config.cs for Duende IdentityServer v7

The model types are the same; the namespace changes and a few defaults are worth making explicit.

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;
using System.Collections.Generic;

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
                AllowedScopes =
                {
                    IdentityServerConstants.StandardScopes.OpenId,
                    IdentityServerConstants.StandardScopes.Profile,
                    "api1"
                }
            }
        };
}
```

## What changed / to check
- `IdentityServer4.Models` → `Duende.IdentityServer.Models`; added `Duende.IdentityServer` for `IdentityServerConstants` (optional, strings work too).
- File-scoped namespace is optional (C# 10+, net8.0).
- All properties used are still supported in v7. `RequirePkce` defaults to `true` already.
- Newer optional client settings you may consider: `RequirePushedAuthorization`, `RequireDPoP`, `CoordinateLifetimeWithUserSession`, `AllowOfflineAccess` (for refresh tokens).
- Audience: if your API expects `aud = "api1"`, keep the ApiResource; if it expects `aud = "{issuer}/resources"`, set `options.EmitStaticAudienceClaim = true`.
- Replace the `"secret"` secrets with real secrets from configuration for production.
- If using EF stores, the mappers are in `Duende.IdentityServer.EntityFramework.Mappers` (`client.ToEntity()`).
