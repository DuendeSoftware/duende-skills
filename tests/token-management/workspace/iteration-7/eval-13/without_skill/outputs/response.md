# Token caching in v4

- **Client credentials tokens**: v4 switched from directly using `IDistributedCache` to **`HybridCache`** (Microsoft.Extensions.Caching.Hybrid). By default this is an in-memory L1 cache; if you register an `IDistributedCache` (e.g. Redis), HybridCache uses it as L2 automatically, so multi-instance deployments share tokens. HybridCache also gives stampede protection (only one concurrent token request per key).
- Cache key = prefix + client name + scope/resource (+ DPoP key thumbprint), so different parameters don't collide. Configure `CacheKeyPrefix` and `CacheLifetimeBuffer` (default 60s — token treated as expired that long before actual expiry) on `ClientCredentialsTokenManagementOptions`. Entries expire based on `expires_in`.
- You can force a new token with `forceRenewal: true` (`TokenRequestParameters.ForceTokenRenewal`); the handler does this automatically on a 401.
- **User tokens**: not cached in a cache by default — they're stored in the authentication session (cookie) via `IUserTokenStore` (default `AuthenticationSessionUserAccessTokenStore`). For Blazor Server or server-side needs, plug a custom `IUserTokenStore`. Refreshes are synchronized per refresh token to avoid concurrent refreshes.
- You can replace the cache by implementing `IClientCredentialsTokenCache`.
