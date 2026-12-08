# Token caching in Duende.AccessTokenManagement v4

## Client credentials tokens: HybridCache (default)
- v4 caches machine-to-machine tokens in **`HybridCache`** (Microsoft.Extensions.Caching.Hybrid, .NET 9+). v3 used `IDistributedCache`.
- `HybridCache` has two tiers:
  - **L1, in-memory:** always on. You don't need to register anything.
  - **L2, remote/distributed:** used automatically if an `IDistributedCache` is registered, for example `AddStackExchangeRedisCache(...)`. Use this for multi-instance deployments.
- In v3 you had to call `AddDistributedMemoryCache()` or register Redis yourself, or token requests failed.

```csharp
services.AddStackExchangeRedisCache(o => o.Configuration = "redis:6379"); // optional L2

services.AddClientCredentialsTokenManagement(options =>
{
    options.CacheLifetimeBuffer = 60;          // default 60 s; tokens are refreshed this long before expiry
    options.CacheKeyPrefix = "MyApp.ATM::";
});
```

Other options:
- `DefaultCacheLifetime`: 5 minutes. Used before the real token expiry is known.
- `UseCacheAutoTuning`: default `false`. When `true`, the cache entry lifetime follows the token's real expiry.
- `LocalCacheExpiration`: 1 minute (L1 lifetime).
- `NonceStoreKeyPrefix`: prefix for DPoP nonce entries.
- v4.3+ adds per-client overrides through `ConfigureClientCache("name", ...)`.

**Cache key:** `{CacheKeyPrefix}::{client_name}::hashed(scope)::hashed(resource)`. Implement `IClientCredentialsCacheKeyGenerator` if you need custom keys.

**Customizing:**
- To use a dedicated cache for this library only: `services.AddKeyedSingleton<HybridCache>(ServiceProviderKeys.ClientCredentialsTokenCache, ...)`.
- To replace the cache completely: implement `IClientCredentialsTokenCache`.
- To encrypt tokens when Redis is shared with other apps: register a custom `IHybridCacheSerializer<ClientCredentialsToken>` backed by Data Protection.

## User tokens
User access and refresh tokens aren't stored in HybridCache. By default, `IUserTokenStore` keeps them in the ASP.NET Core authentication session (the cookie, which needs `SaveTokens = true`). You can replace it, for example with server-side sessions or the Blazor Server store.

## Rule
Don't cache tokens in your own code. Call `GetAccessTokenAsync` every time, or use the HttpClientFactory handlers. The library serves the token from cache.
