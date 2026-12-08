# Server-side sessions with hardened lifetimes

Server-side sessions (Duende IdentityServer 6.1+, Business edition or higher) store the authentication ticket in a store, so the cookie only holds a session key. That lets IdentityServer list, revoke and expire sessions centrally, and trigger back-channel logout when a session ends.

## Program.cs

```csharp
builder.Services.AddIdentityServer(options =>
    {
        // ---- Authentication cookie: absolute 8h, no sliding ----
        options.Authentication.CookieLifetime = TimeSpan.FromHours(8);
        options.Authentication.CookieSlidingExpiration = false;
        options.Authentication.CookieSameSiteMode = SameSiteMode.Lax;

        // ---- Server-side session cleanup ----
        options.ServerSideSessions.RemoveExpiredSessions = true;
        options.ServerSideSessions.RemoveExpiredSessionsFrequency = TimeSpan.FromMinutes(10);
        options.ServerSideSessions.RemoveExpiredSessionsBatchSize = 100;

        // Notify clients when the session expires (not just on explicit logout)
        options.ServerSideSessions.ExpiredSessionsTriggerBackchannelLogout = true;

        options.ServerSideSessions.UserDisplayNameClaimType = "name";
    })
    .AddServerSideSessions()               // in-memory store, fine for dev only
    // Production: persist sessions so they survive restarts and are shared across nodes
    // .AddOperationalStore(o => o.ConfigureDbContext = b => b.UseSqlServer(cs))
    // .AddServerSideSessions()  // uses the EF store from the operational store
    .AddSigningCredential(/* real key / automatic key management */)
    .AddInMemoryIdentityResources(/* ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryClients(clients);
```

## `web.app` client: back-channel logout and lifetimes tied to the session

```csharp
new Client
{
    ClientId = "web.app",
    ClientName = "Main Web Application",
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    ClientSecrets = { new Secret(builder.Configuration["ClientSecrets:WebApp"]!.Sha256()) },

    RedirectUris = { "https://app.example.com/signin-oidc" },
    PostLogoutRedirectUris = { "https://app.example.com/signout-callback-oidc" },

    // ---- Back-channel logout ----
    BackChannelLogoutUri = "https://app.example.com/bff/backchannel",
    BackChannelLogoutSessionRequired = true,   // include sid in logout token
    FrontChannelLogoutUri = null,

    AllowedScopes = { "openid", "profile", "email", "catalog.read", "catalog.write" },

    // ---- Lifetimes tied to the user session ----
    CoordinateLifetimeWithUserSession = true,  // refresh/access tokens die with the session;
                                               // token use also extends session activity accordingly
    AccessTokenLifetime = 600,                 // 10 minutes
    AllowOfflineAccess = true,
    RefreshTokenUsage = TokenUsage.OneTimeOnly,
    RefreshTokenExpiration = TokenExpiration.Absolute,
    AbsoluteRefreshTokenLifetime = 28800,      // never outlive the 8h session
    UserSsoLifetime = 28800,                   // force re-auth after 8h for this client
},
```

You can also turn coordination on for all clients with `options.Authentication.CoordinateClientLifetimesWithUserSession = true`.

## Client side (BFF)

The endpoint `https://app.example.com/bff/backchannel` is what Duende.BFF maps by default. In the web app:

```csharp
builder.Services.AddBff()
    .AddServerSideSessions();   // the BFF needs its own server-side sessions to revoke by sid/sub

app.MapBffManagementEndpoints(); // maps /bff/login, /bff/logout, /bff/user, /bff/backchannel
```

## How it fits together

1. A user logs in. IdentityServer creates a session record with an 8 hour absolute expiry. The cookie doesn't slide.
2. Every 10 minutes, the cleanup job removes expired sessions. Because `ExpiredSessionsTriggerBackchannelLogout = true`, it POSTs a signed logout token (`sub`, `sid`) to `/bff/backchannel` for each client in that session.
3. The BFF validates the logout token and deletes its local session. The user is signed out of the app too.
4. With `CoordinateLifetimeWithUserSession`, refresh tokens (and the introspection of reference tokens) are rejected once the server-side session is gone. So a client can't keep refreshing after the user's session ends.

## Watch out for

- **In-memory store.** Sessions disappear on restart and aren't shared between nodes. Use the EF operational store, or your own `IServerSideSessionStore`, in production.
- **Clock and timing.** Expired sessions are noticed up to 10 minutes late, because that is the cleanup interval. Logout happens within that window, not at the exact second.
- **Reachability.** IdentityServer must be able to reach `https://app.example.com/bff/backchannel` server-to-server: DNS, firewall and TLS trust. Failures are logged but not retried by default.
- **Lockstep lifetimes.** If the client's own cookie lifetime is longer than 8 hours, the user still sees a session in the app until back-channel logout arrives. Align the client cookie too (for example 8 hours, no sliding).
- **Licensing.** Server-side sessions and coordinated lifetimes need Business edition or higher.
- **Back-channel logout and the `sid` claim.** Make sure the client stores `sid` (BFF does) so logout by session works.
