# Refresh tokens for `web_app`

Refresh tokens are only issued when the client is allowed offline access **and** requests the `offline_access` scope. Update the `web_app` client:

```csharp
new Client
{
    ClientId = "web_app",
    ClientName = "Web Application",
    AllowedGrantTypes = GrantTypes.Code,
    ClientSecrets = { new Secret("secret".Sha256()) },
    RedirectUris = { "https://localhost:5002/signin-oidc" },
    PostLogoutRedirectUris = { "https://localhost:5002/signout-callback-oidc" },
    AllowedScopes = { "openid", "profile", "api1", "offline_access" },
    AccessTokenLifetime = 3600,

    // Refresh tokens
    AllowOfflineAccess = true,
    RefreshTokenExpiration = TokenExpiration.Sliding,
    AbsoluteRefreshTokenLifetime = 2592000,   // 30 days
    SlidingRefreshTokenLifetime = 86400,      // 1 day
    RefreshTokenUsage = TokenUsage.ReUse      // default, kept explicit
}
```

Notes:
- `AllowOfflineAccess = true` is what enables refresh tokens; the client must request `offline_access` (e.g. `options.Scope.Add("offline_access")` in the OIDC handler).
- `RefreshTokenExpiration = Sliding` makes the 1‑day sliding window apply; the token can never outlive the 30‑day absolute limit.
- `ReUse` means the same handle is returned on each refresh (default).
- Use a persistent operational store (e.g. `AddOperationalStore` with EF Core) in production so refresh tokens survive restarts.
