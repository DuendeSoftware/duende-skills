# Server-side sessions with expiry-driven back-channel logout

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
    {
        options.ServerSideSessions.UserDisplayNameClaimType = "name";

        // remove expired sessions periodically
        options.ServerSideSessions.RemoveExpiredSessions = true;
        options.ServerSideSessions.RemoveExpiredSessionsFrequency = TimeSpan.FromMinutes(5);

        // when an expired session is removed, notify clients via back-channel logout
        options.ServerSideSessions.ExpiredSessionsTriggerBackchannelLogout = true;
    })
    .AddServerSideSessions() // in-memory by default; use the EF operational store (or a custom store) in production
    .AddInMemoryIdentityResources(new IdentityResource[]
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    })
    .AddInMemoryApiScopes(new[] { new ApiScope("api") })
    .AddInMemoryClients(new[]
    {
        new Client
        {
            ClientId = "web",
            ClientSecrets = { new Secret(builder.Configuration["Clients:Web:Secret"]!.Sha256()) },
            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            RedirectUris = { "https://web.example.com/signin-oidc" },
            PostLogoutRedirectUris = { "https://web.example.com/signout-callback-oidc" },

            BackChannelLogoutUri = "https://web.example.com/bff/backchannel", // or your back-channel endpoint
            BackChannelLogoutSessionRequired = true,

            AllowOfflineAccess = true,
            AllowedScopes = { "openid", "profile", "api" },

            // tie token lifetimes to the server-side session
            CoordinateLifetimeWithUserSession = true
        }
    });

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

You can also turn coordination on globally with `options.Authentication.CoordinateClientLifetimesWithUserSession = true;`.

## What happens
- `AddServerSideSessions()` stores the authentication session on the server instead of only in the cookie. That lets you query sessions, revoke them, and expire them.
- Every 5 minutes, a background job deletes expired sessions. With `ExpiredSessionsTriggerBackchannelLogout`, each client in that session that has a `BackChannelLogoutUri` gets a logout token.
- `CoordinateLifetimeWithUserSession`:
  - When the session ends (logout, expiry or admin revocation), the user's refresh tokens (and reference tokens) for that client are revoked.
  - Using a refresh token extends the session's sliding expiry, so an active app keeps the session alive.
- For production with several instances, persist sessions with `.AddOperationalStore(...)` (EF), which includes the server-side sessions table, so the cleanup job and the session data are shared.
- Clients must implement the back-channel logout endpoint (Duende.BFF does this out of the box) and sign the user out locally.
