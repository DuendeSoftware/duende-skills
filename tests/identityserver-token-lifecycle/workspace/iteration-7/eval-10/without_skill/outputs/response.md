# Reference tokens for offline-capable field apps?

Probably not. Reference tokens are opaque handles: every API call must be validated by the API calling IdentityServer's introspection endpoint (or a cache of that result). That is what makes instant revocation possible — but it also means:

- **They don't work offline.** If the field device or the API can't reach IdentityServer, the token can't be validated. For apps that operate with intermittent connectivity (and especially if any local/edge API validates tokens), self-contained JWTs are the better fit.
- Extra latency and load on IdentityServer for every request (mitigated with caching, which in turn weakens the "instant" revocation).

Recommended approach for offline-capable clients:
- Keep **JWT access tokens** with a **short lifetime** (e.g. 5–15 minutes). Revocation is then effectively bounded by the lifetime.
- Use **refresh tokens** (`AllowOfflineAccess = true`, `offline_access` scope) for long-lived sessions, with `RefreshTokenUsage = OneTimeOnly` rotation and sliding expiration. Refresh tokens *can* be revoked instantly at the revocation endpoint (or by removing persisted grants), cutting off the device the next time it tries to refresh.
- Consider DPoP / sender-constrained tokens for stolen-token protection.
- If you truly need instant revocation for specific high-risk APIs reachable only online, those APIs could use reference tokens via a separate client.

```csharp
new Client
{
    ClientId = "mobile_app",
    AllowedGrantTypes = GrantTypes.Code,
    RequireClientSecret = false,
    RequirePkce = true,
    RedirectUris = { "myapp://callback" },
    PostLogoutRedirectUris = { "myapp://signout" },
    AllowedScopes = { "openid", "profile", "api1", "offline_access" },
    AccessTokenType = AccessTokenType.Jwt,
    AccessTokenLifetime = 600,
    AllowOfflineAccess = true,
    RefreshTokenUsage = TokenUsage.OneTimeOnly,
    RefreshTokenExpiration = TokenExpiration.Sliding,
    SlidingRefreshTokenLifetime = 1296000,   // 15 days
    AbsoluteRefreshTokenLifetime = 2592000   // 30 days
}
```
