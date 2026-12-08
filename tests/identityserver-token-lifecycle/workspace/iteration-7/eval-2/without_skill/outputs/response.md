# Reference tokens for `web_app`

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    .AddInMemoryClients(new List<Client>
    {
        new Client
        {
            ClientId = "web_app",
            ClientName = "Web Application",
            AllowedGrantTypes = GrantTypes.Code,
            ClientSecrets = { new Secret("secret".Sha256()) },
            RedirectUris = { "https://localhost:5002/signin-oidc" },
            PostLogoutRedirectUris = { "https://localhost:5002/signout-callback-oidc" },
            AllowedScopes = { "openid", "profile", "api1" },
            AccessTokenType = AccessTokenType.Reference,
            AccessTokenLifetime = 900 // 15 minutes
        },
        // m2m_client and mobile_app unchanged ...
    })
    .AddInMemoryApiScopes(new List<ApiScope>
    {
        new ApiScope("api1", "API 1")
    })
    .AddInMemoryApiResources(new List<ApiResource>
    {
        new ApiResource("api1_resource")
        {
            Scopes = { "api1" },
            // Used by the API to authenticate at the introspection endpoint
            ApiSecrets = { new Secret("api1_secret".Sha256()) }
        }
    })
    // identity resources, test users unchanged ...
    ;
```

## API side
The API validates reference tokens via introspection (`Duende.AspNetCore.Authentication.OAuth2Introspection` / `IdentityModel.AspNetCore.OAuth2Introspection`):

```csharp
builder.Services.AddAuthentication("token")
    .AddOAuth2Introspection("token", options =>
    {
        options.Authority = "https://localhost:5001";
        options.ClientId = "api1_resource";   // ApiResource name
        options.ClientSecret = "api1_secret";
        options.EnableCaching = true;         // optional; shortens revocation effectiveness
        options.CacheDuration = TimeSpan.FromMinutes(1);
    });
```

## Revocation
Revoke via the revocation endpoint (`/connect/revocation`) with `token_type_hint=access_token`, authenticating as `web_app`. The next introspection call returns `active: false`.

Store the secret outside source code in production, and use a persistent operational store since reference tokens are stored server-side.
