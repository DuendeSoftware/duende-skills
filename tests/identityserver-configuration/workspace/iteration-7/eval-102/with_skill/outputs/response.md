# React SPA client at https://spa.myapp.com

## Recommendation first: consider the BFF pattern

For browser apps, Duende's recommendation is the **Backend-for-Frontend (BFF)** pattern: tokens stay server-side, the SPA uses a cookie, and the client is *confidential*. If you can, use the BFF variant below. If you must run a pure browser-based (public) client, use the second variant — it's configured as securely as possible.

## Option A (recommended): SPA + BFF (confidential)

```csharp
new Client
{
    ClientId = "spa.bff",
    ClientName = "MyApp SPA (BFF)",
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    RequireClientSecret = true, // BFF host holds the secret
    ClientSecrets = { new Secret(builder.Configuration["Clients:SpaBff:SecretHash"]) },

    RedirectUris = { "https://spa.myapp.com/signin-oidc" },
    PostLogoutRedirectUris = { "https://spa.myapp.com/signout-callback-oidc" },
    BackChannelLogoutUri = "https://spa.myapp.com/bff/backchannel",

    AllowOfflineAccess = true,
    RefreshTokenUsage = TokenUsage.OneTimeOnly,

    AllowedScopes =
    {
        IdentityServerConstants.StandardScopes.OpenId,
        IdentityServerConstants.StandardScopes.Profile,
        "orders.read"
    }
}
```

## Option B: pure browser SPA (public client)

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    options.Events.RaiseErrorEvents = true;
    options.Events.RaiseInformationEvents = true;
    options.Events.RaiseFailureEvents = true;
    options.Events.RaiseSuccessEvents = true;
})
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
            ClientName = "MyApp React SPA",

            // Authorization code + PKCE (never implicit)
            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            RequireClientSecret = false, // public client: a browser can't keep a secret

            RedirectUris = { "https://spa.myapp.com/callback" },
            PostLogoutRedirectUris = { "https://spa.myapp.com/" },

            // Needed for the SPA's cross-origin calls to the token endpoint
            AllowedCorsOrigins = { "https://spa.myapp.com" },

            // Refresh tokens
            AllowOfflineAccess = true,
            RefreshTokenUsage = TokenUsage.OneTimeOnly,      // rotate - essential for public clients
            RefreshTokenExpiration = TokenExpiration.Sliding,
            SlidingRefreshTokenLifetime = 60 * 60 * 8,        // 8 hours
            AbsoluteRefreshTokenLifetime = 60 * 60 * 24,      // 1 day max
            CoordinateLifetimeWithUserSession = true,

            AccessTokenLifetime = 60 * 15, // short-lived (15 min)

            AllowedScopes =
            {
                IdentityServerConstants.StandardScopes.OpenId,
                IdentityServerConstants.StandardScopes.Profile,
                "orders.read"
                // offline_access is granted via AllowOfflineAccess
            }
        }
    });

var app = builder.Build();
app.UseIdentityServer();
app.UseAuthorization();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

## Key points

- `GrantTypes.Code` + PKCE; implicit flow is deprecated.
- `RequireClientSecret = false` — a SPA is a public client.
- `AllowedCorsOrigins` must be the origin (scheme+host+port, no path/trailing slash).
- `AllowOfflineAccess = true` is required for refresh tokens; the SPA requests `offline_access`. Use `OneTimeOnly` rotation and short lifetimes because browser-stored refresh tokens are exposed to XSS.
- `openid` is mandatory; `profile` gives the user profile claims.
- Redirect URIs must match exactly (no trailing slash mismatch).
- Consider DPoP for sender-constrained tokens if staying with a public client.
