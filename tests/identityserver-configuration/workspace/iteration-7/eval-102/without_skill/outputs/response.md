# React SPA client

For a browser-based SPA, the best practice today is the **Backend-for-Frontend (BFF)** pattern (e.g. Duende.BFF): the SPA host acts as a confidential client and keeps tokens out of the browser. If you must use a pure public client, use authorization code + PKCE with no secret and rotating refresh tokens.

## Option A (recommended): BFF, a confidential client
```csharp
new Client
{
    ClientId = "spa-bff",
    ClientSecrets = { new Secret(builder.Configuration["Clients:SpaBff:Secret"]!.Sha256()) },
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    RedirectUris = { "https://spa.myapp.com/signin-oidc" },
    PostLogoutRedirectUris = { "https://spa.myapp.com/signout-callback-oidc" },
    BackChannelLogoutUri = "https://spa.myapp.com/bff/backchannel",
    AllowOfflineAccess = true,
    AllowedScopes = { "openid", "profile", "orders.read" }
}
```

## Option B: public SPA client
```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(new IdentityResource[]
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    })
    .AddInMemoryApiScopes(new[] { new ApiScope("orders.read", "Read orders") })
    .AddInMemoryClients(new[]
    {
        new Client
        {
            ClientId = "react-spa",
            ClientName = "React SPA",
            RequireClientSecret = false,          // public client
            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            RedirectUris = { "https://spa.myapp.com/callback" },
            PostLogoutRedirectUris = { "https://spa.myapp.com/" },
            AllowedCorsOrigins = { "https://spa.myapp.com" },
            AllowedScopes = { "openid", "profile", "orders.read" },

            AllowOfflineAccess = true,
            RefreshTokenUsage = TokenUsage.OneTimeOnly,   // rotation (required for public clients)
            RefreshTokenExpiration = TokenExpiration.Sliding,
            SlidingRefreshTokenLifetime = 60 * 60 * 24,   // 1 day
            AbsoluteRefreshTokenLifetime = 60 * 60 * 24 * 7,
            AccessTokenLifetime = 300,
            RequireConsent = false
        }
    });

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

Key points:
- Never use the implicit flow. Use code + PKCE.
- `AllowedCorsOrigins` is required because the browser calls the token endpoint directly.
- `AllowOfflineAccess = true` enables the `offline_access` scope, which is how the client gets refresh tokens.
- Public clients should use one-time refresh tokens and short access token lifetimes. Consider DPoP for sender-constrained tokens.
