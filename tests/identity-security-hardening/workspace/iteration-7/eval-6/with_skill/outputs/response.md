# Server-side sessions with hardened lifetimes

## Program.cs (relevant parts)

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;
using Serilog;

var builder = WebApplication.CreateBuilder(args);

builder.Host.UseSerilog((ctx, lc) => lc
    .WriteTo.Console()
    .ReadFrom.Configuration(ctx.Configuration));

var idsvrBuilder = builder.Services.AddIdentityServer(options =>
{
    // --- Authentication cookie: absolute 8 h, no sliding ---
    options.Authentication.CookieLifetime = TimeSpan.FromHours(8);
    options.Authentication.CookieSlidingExpiration = false;

    // Tie refresh tokens etc. to the user's session (global default for all clients)
    options.Authentication.CoordinateClientLifetimesWithUserSession = true;

    // --- Server-side session cleanup ---
    options.ServerSideSessions.RemoveExpiredSessions = true;
    options.ServerSideSessions.RemoveExpiredSessionsFrequency = TimeSpan.FromMinutes(10);

    // Notify clients via back-channel logout when a session expires
    options.ServerSideSessions.ExpiredSessionsTriggerBackchannelLogout = true;
});

idsvrBuilder
    .AddServerSideSessions()      // enables server-side sessions (no "Enabled" option)
    .AddDeveloperSigningCredential() // replace with automatic key management for prod
    .AddInMemoryIdentityResources(/* unchanged */)
    .AddInMemoryApiScopes(/* unchanged */)
    .AddInMemoryClients(new List<Client>
    {
        new Client
        {
            ClientId = "web.app",
            ClientName = "Main Web Application",
            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            ClientSecrets = { new Secret(builder.Configuration["ClientSecrets:WebApp"]!.Sha256()) },

            RedirectUris = { "https://app.example.com/signin-oidc" },
            PostLogoutRedirectUris = { "https://app.example.com/signout-callback-oidc" },

            // --- Back-channel logout ---
            BackChannelLogoutUri = "https://app.example.com/bff/backchannel",
            BackChannelLogoutSessionRequired = true,   // include sid in the logout token

            // --- Coordinated lifetimes ---
            CoordinateLifetimeWithUserSession = true,

            AllowedScopes = { "openid", "profile", "email", "catalog.read", "catalog.write" },
            AllowOfflineAccess = true,
            AccessTokenLifetime = 300,
            RefreshTokenUsage = TokenUsage.OneTimeOnly,
            RefreshTokenExpiration = TokenExpiration.Absolute,
            AbsoluteRefreshTokenLifetime = 28800      // ≤ session lifetime (8 h)
        },
        // ... other clients ...
    });
```

## What each setting does
| Setting | Effect |
|---|---|
| `AddServerSideSessions()` | Stores the session ticket on the server; the cookie only holds a session id. Sessions can be queried and revoked centrally (`ISessionManagementService`). |
| `CookieLifetime = 8h` + `CookieSlidingExpiration = false` | Hard cap: the user must log in again 8 h after authenticating, however active they are. |
| `RemoveExpiredSessions` / `RemoveExpiredSessionsFrequency = 10 min` | Background job removes expired sessions every 10 minutes. |
| `ExpiredSessionsTriggerBackchannelLogout = true` | When cleanup removes an expired session, IdentityServer sends a back-channel logout token to each client in that session, so the apps end their local sessions too. |
| `CoordinateClientLifetimesWithUserSession` (global) / `CoordinateLifetimeWithUserSession` (client) | Refresh token use and introspection check the server-side session; once it has ended, refresh fails and clients are notified. |
| `BackChannelLogoutUri` + `BackChannelLogoutSessionRequired` | Server-to-server logout notification (preferred over front-channel iframes, which third-party cookie blocking breaks). |

## Things to watch
- **Licensing:** server-side sessions need the Standard edition or above (legacy Business/Enterprise). In **v8 a missing entitlement throws at startup**.
- **Persistent store:** in-memory sessions disappear on restart and aren't shared between instances. Use the EF Core operational store (`AddOperationalStore`, which includes the `ServerSideSessions` table) for production / load-balanced setups.
- **Cleanup runs on every instance** unless you coordinate it. That's harmless but adds DB load; you can turn it off on all but one node.
- **Back-channel delivery:** IdentityServer must be able to reach `https://app.example.com/bff/backchannel` over the network (egress, TLS trust). The BFF must map the endpoint (`app.MapBffManagementEndpoints()` in Duende.BFF) and validate the logout token (signature, `iss`, `aud`, `events` claim, and `sid`/`sub`).
- **Client cookie lifetime:** set the web app's own cookie lifetime to ≤ 8 h and use server-side sessions in the BFF too (`AddServerSideSessions()` in BFF), so back-channel logout can actually revoke its session.
- Keep the refresh token's absolute lifetime ≤ the session lifetime so nothing outlives the user's login.
