# Reference tokens for offline-capable field apps? Probably not.

Reference tokens do give **immediate revocation**: the token is just a handle; delete the record in the persisted grant store (or call `/connect/revocation`) and the next introspection returns inactive.

But the price is a **hard network dependency**: an API can't validate a reference token on its own — it must call IdentityServer's introspection endpoint (or use an introspection cache) on each request. That's a poor fit for offline / intermittently connected scenarios:

- If the API that the field app calls runs locally/at the edge and can't reach IdentityServer, every request fails (or you rely on a cache, which defeats instant revocation anyway).
- If the API is central and online, the field app can't call it offline regardless of token type, so the "offline" part concerns the client, not the token format.

**Recommended approach for field apps:**

1. Keep **JWT access tokens** (self-contained, validated offline with cached JWKS) with **short lifetimes** (5–15 min).
2. Use **refresh tokens** (`AllowOfflineAccess = true`, `offline_access` scope) for longevity. Refresh tokens are stored server-side and **are revocable** — revoke them to cut off access at the next refresh (worst case: one access-token lifetime).
3. Default `RefreshTokenUsage = ReUse` is better for flaky networks (one-time tokens can be lost if the response drops). Use sliding expiration with an absolute cap.
4. Consider sender-constraining (DPoP) for the public mobile client.

```csharp
new Client
{
    ClientId = "mobile_app",
    AllowedGrantTypes = GrantTypes.Code,
    RequireClientSecret = false,
    RequirePkce = true,
    RedirectUris = { "myapp://callback" },
    PostLogoutRedirectUris = { "myapp://signout" },
    AllowedScopes = { "openid", "profile", "api1" },
    AccessTokenType = AccessTokenType.Jwt,          // default
    AccessTokenLifetime = 600,                      // 10 min
    AllowOfflineAccess = true,
    RefreshTokenUsage = TokenUsage.ReUse,
    RefreshTokenExpiration = TokenExpiration.Sliding,
    SlidingRefreshTokenLifetime = 7 * 86400,
    AbsoluteRefreshTokenLifetime = 30 * 86400
}
```

Use reference tokens where APIs are always online and truly need instant revocation (sensitive APIs) — remember then to give the `ApiResource` an `ApiSecrets` entry for introspection, and set `CoordinateLifetimeWithUserSession` if logout should revoke them.
