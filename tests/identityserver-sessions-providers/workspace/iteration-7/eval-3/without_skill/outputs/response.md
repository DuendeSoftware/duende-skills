# Inactivity timeout / coordinated session lifetime

```csharp
builder.Services.AddIdentityServer(options =>
    {
        // 8-hour absolute cookie, no sliding
        options.Authentication.CookieLifetime = TimeSpan.FromHours(8);
        options.Authentication.CookieSlidingExpiration = false;

        // Tie client token activity to the server-side session for all clients
        options.Authentication.CoordinateClientLifetimesWithUserSession = true;

        // When the cleanup job removes expired sessions, notify clients
        options.ServerSideSessions.RemoveExpiredSessions = true;
        options.ServerSideSessions.ExpiredSessionsTriggerBackchannelLogout = true;
    })
    .AddInMemoryIdentityResources(/* ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryClients(new List<Client>
    {
        new Client
        {
            ClientId = "web.app",
            ClientName = "Main Web Application",
            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            ClientSecrets = { new Secret("WebAppSecret".Sha256()) },
            RedirectUris = { "https://app.example.com/signin-oidc" },
            PostLogoutRedirectUris = { "https://app.example.com/signout-callback-oidc" },
            AllowedScopes = { "openid", "profile", "email", "catalog.read", "catalog.write" },
            AllowOfflineAccess = true,

            // Short access token: each refresh reaches IdentityServer and counts as activity
            AccessTokenLifetime = 300,
            RefreshTokenUsage = TokenUsage.OneTimeOnly,

            BackChannelLogoutUri = "https://app.example.com/bff/backchannel",
            BackChannelLogoutSessionRequired = true,

            AllowedCorsOrigins = { "https://app.example.com" }
        },
        // ... other clients unchanged ...
    })
    .AddOperationalStore(o =>
        o.ConfigureDbContext = b => b.UseSqlServer(connectionString))
    .AddServerSideSessions();
```

How it fits together:
- Server-side sessions are required. Coordination and back-channel logout on expiry only work when the session lives in the store.
- With `CoordinateClientLifetimesWithUserSession`, refresh-token and introspection requests check that the user's session is still valid. They also extend the session when sliding applies. Here sliding is off, so the session ends 8 hours after sign-in no matter how active the user is.
- When the session expires, the cleanup job deletes it, revokes its tokens, and sends a back-channel logout to `https://app.example.com/bff/backchannel`.
- You can also enable coordination for a single client with `Client.CoordinateLifetimeWithUserSession = true`. Here it's set globally.
