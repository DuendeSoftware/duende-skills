# Server-side sessions with back-channel logout on expiry

## Program.cs

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    // Clean up expired sessions every 5 minutes
    options.ServerSideSessions.RemoveExpiredSessions = true; // default
    options.ServerSideSessions.RemoveExpiredSessionsFrequency = TimeSpan.FromMinutes(5);

    // Send back-channel logout to all clients in the session when it expires
    options.ServerSideSessions.ExpiredSessionsTriggerBackchannelLogout = true;

    // Tie client token lifetimes (incl. refresh tokens) to the user session
    options.Authentication.CoordinateClientLifetimesWithUserSession = true;

    options.Events.RaiseErrorEvents = true;
    options.Events.RaiseInformationEvents = true;
    options.Events.RaiseFailureEvents = true;
    options.Events.RaiseSuccessEvents = true;
})
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    // Enables server-side sessions (there is no options.ServerSideSessions.Enabled)
    .AddServerSideSessions();
    // Production: persist sessions, e.g. .AddEntityFrameworkOperationalStore(...) or Duende Storage,
    // otherwise the default in-memory session store is lost on restart and not shared across nodes.

var app = builder.Build();

app.UseIdentityServer();
app.UseAuthorization();

app.MapGet("/", () => "IdentityServer is running");

app.Run();
```

## Clients need a back-channel logout endpoint

```csharp
new Client
{
    ClientId = "web",
    AllowedGrantTypes = GrantTypes.Code,
    ClientSecrets = { new Secret(builder.Configuration["Clients:Web:SecretHash"]) },
    RedirectUris = { "https://web.example.com/signin-oidc" },
    PostLogoutRedirectUris = { "https://web.example.com/signout-callback-oidc" },

    BackChannelLogoutUri = "https://web.example.com/bff/backchannel",
    BackChannelLogoutSessionRequired = true,

    AllowOfflineAccess = true,
    // Per-client alternative to the global setting:
    // CoordinateLifetimeWithUserSession = true,

    AllowedScopes = { IdentityServerConstants.StandardScopes.OpenId, IdentityServerConstants.StandardScopes.Profile }
}
```

## How it fits together

- `AddServerSideSessions()` stores the session in a server-side store (cookie only holds a reference) → enables session queries, termination and expiry processing.
- The cleanup job runs every 5 minutes, removes expired sessions and — because `ExpiredSessionsTriggerBackchannelLogout = true` — sends logout tokens to every client's `BackChannelLogoutUri`. (Clients with coordinated lifetimes are notified regardless.)
- `CoordinateClientLifetimesWithUserSession = true`: when the session ends (logout or expiry), refresh tokens issued in that session are revoked; refreshing extends the session (sliding).
- 8.1 with Duende Storage: the Storage purge removes expired sessions instead, and jobs are coordinated across nodes (tune `Lease` on `ServerSideSessionOptions`).
- Server-side sessions require Business/Standard edition or higher.
