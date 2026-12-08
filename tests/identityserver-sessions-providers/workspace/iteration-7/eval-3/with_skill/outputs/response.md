# Inactivity timeout configuration

Inactivity timeout needs three things:
1. **Server-side sessions**, so there is a central record of user activity.
2. **Coordinated client lifetimes**: refresh, userinfo and introspection calls that carry a `sid` extend the session, and the session ending revokes the client's tokens.
3. **Back-channel logout** when a session expires.

```csharp
builder.Services.AddIdentityServer(options =>
    {
        // 8-hour session, no sliding
        options.Authentication.CookieLifetime = TimeSpan.FromHours(8);
        options.Authentication.CookieSlidingExpiration = false;

        // Coordinate all clients' token lifetimes with the user session (global)
        options.Authentication.CoordinateClientLifetimesWithUserSession = true;

        // Expired sessions notify clients via back-channel logout
        // (coordinated clients are always notified; this also covers the rest)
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
            BackChannelLogoutUri = "https://app.example.com/bff/backchannel",
            BackChannelLogoutSessionRequired = true,
            AllowedScopes = { "openid", "profile", "email", "catalog.read", "catalog.write" },
            AllowOfflineAccess = true,
            AccessTokenLifetime = 300, // 5 minutes: frequent refreshes signal activity
            RefreshTokenUsage = TokenUsage.OneTimeOnly,
            AllowedCorsOrigins = { "https://app.example.com" }
        },
        // ... other clients unchanged
    })
    .AddOperationalStore(o => o.ConfigureDbContext = b => b.UseSqlServer(connectionString))
    .AddServerSideSessions();
```

## How it fits together
- Each time `web.app` refreshes its 5-minute access token, IdentityServer checks that the session still exists. If it does, the session is extended by its original duration; if it doesn't, the refresh fails with `invalid_grant`. Keep the access token lifetime well below the session lifetime so refreshes happen often enough to count as activity.
- About **"absolute, no sliding"**: `CookieSlidingExpiration = false` stops the browser cookie from sliding. However, coordinated token use still extends the *server-side* session. Also, signing into additional clients re-issues the cookie. If you need a true hard cap at 8 hours, also set `UserSsoLifetime = 8 * 3600` and `RefreshTokenExpiration = TokenExpiration.Absolute` with `AbsoluteRefreshTokenLifetime = 8 * 3600` on `web.app`. For a strict deadline counted from login, enforce `auth_time` + 8h in a custom token request validator.
- When the session expires, the cleanup job removes it, revokes the refresh and reference tokens, and posts a logout token to `https://app.example.com/bff/backchannel`. The BFF must handle that request by ending its own session.
- If you use ASP.NET Identity, set the lifetime with `ConfigureApplicationCookie(o => { o.ExpireTimeSpan = TimeSpan.FromHours(8); o.SlidingExpiration = false; })` instead of `CookieLifetime`.
- Use a durable session store in production, and share Data Protection keys across instances.
