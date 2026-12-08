# Refresh tokens for `web_app`

Two things are required for a refresh token to be issued: the client needs `AllowOfflineAccess = true`, and the client must request the `offline_access` scope.

```csharp
new Client
{
    ClientId = "web_app",
    ClientName = "Web Application",
    AllowedGrantTypes = GrantTypes.Code,
    ClientSecrets = { new Secret("secret".Sha256()) },
    RedirectUris = { "https://localhost:5002/signin-oidc" },
    PostLogoutRedirectUris = { "https://localhost:5002/signout-callback-oidc" },
    AllowedScopes = { "openid", "profile", "api1" },
    AccessTokenLifetime = 3600,

    // Refresh tokens
    AllowOfflineAccess = true,                               // enables offline_access
    RefreshTokenExpiration = TokenExpiration.Sliding,        // sliding window...
    SlidingRefreshTokenLifetime = 86400,                     // ...1 day (seconds)
    AbsoluteRefreshTokenLifetime = 2592000,                  // hard cap 30 days (seconds)
    RefreshTokenUsage = TokenUsage.ReUse                     // default since v7; explicit for clarity
},
```

Client side (web app) must request `offline_access`:

```csharp
options.Scope.Add("offline_access");
```

Notes:
- With `Sliding`, each use extends the lifetime by 1 day, but never past 30 days from issuance. An unused token expires after 1 day.
- `ReUse` is the default: it's robust to network failures and avoids extra writes to the grant store.
- Consider shortening `AccessTokenLifetime` (e.g. 300–900s) now that refresh tokens provide longevity.
- In production, use a persistent operational store with `EnableTokenCleanup = true` so expired tokens are removed.
