# Mobile app client – refresh token configuration

A mobile app is a **public client**: authorization code + PKCE, no client secret, refresh tokens enabled.

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(new IdentityResource[]
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    })
    .AddInMemoryApiScopes(new[] { new ApiScope("api1") })
    .AddInMemoryClients(new[]
    {
        new Client
        {
            ClientId = "mobile-app",
            ClientName = "Mobile App",

            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            RequireClientSecret = false,
            RedirectUris = { "com.example.mobileapp://callback" },
            PostLogoutRedirectUris = { "com.example.mobileapp://signout" },

            // Enable refresh tokens
            AllowOfflineAccess = true,

            // One-time use: a new refresh token is issued on every refresh (rotation)
            RefreshTokenUsage = TokenUsage.OneTimeOnly,

            // Sliding expiration with a hard cap
            RefreshTokenExpiration = TokenExpiration.Sliding,
            AbsoluteRefreshTokenLifetime = (int)TimeSpan.FromDays(7).TotalSeconds, // 604800
            SlidingRefreshTokenLifetime = (int)TimeSpan.FromDays(1).TotalSeconds,  // 86400

            // Re-run the profile service and refresh claims on each refresh
            UpdateAccessTokenClaimsOnRefresh = true,

            AccessTokenLifetime = 900, // short-lived access tokens (15 min)

            AllowedScopes =
            {
                IdentityServerConstants.StandardScopes.OpenId,
                IdentityServerConstants.StandardScopes.Profile,
                IdentityServerConstants.StandardScopes.OfflineAccess,
                "api1"
            }
        }
    });

var app = builder.Build();
app.UseIdentityServer();
app.UseAuthorization();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

## How the settings interact

| Property | Value | Effect |
|---|---|---|
| `AllowOfflineAccess` | `true` | Required; default `false` means no refresh token |
| `RefreshTokenUsage` | `OneTimeOnly` | Each use consumes the token and returns a new one (default is `ReUse`) |
| `RefreshTokenExpiration` | `Sliding` | Default is `Absolute`; sliding is needed for the 1-day window |
| `SlidingRefreshTokenLifetime` | 86400 s | Token expires if unused for 1 day; each refresh extends it by 1 day |
| `AbsoluteRefreshTokenLifetime` | 604800 s | Never valid beyond 7 days from original issuance, regardless of sliding |
| `UpdateAccessTokenClaimsOnRefresh` | `true` | Claims are re-fetched via `IProfileService` on refresh |

Lifetimes are in **seconds**. Optionally add `CoordinateLifetimeWithUserSession = true` (with server-side sessions) to revoke refresh tokens when the user's session ends. With one-time-use tokens, make sure the app handles concurrent refresh calls (serialize refreshes) to avoid using an already-consumed token.
