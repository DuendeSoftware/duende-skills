# `UseCacheAutoTuning` in v4

**Default: `false`.**

It's set on `ClientCredentialsTokenManagementOptions`, the client credentials token cache settings:

- **`false` (default):** cache entries use the fixed lifetime settings. `DefaultCacheLifetime` (5 minutes) is used for the entry, adjusted by `CacheLifetimeBuffer` (60 s by default). `LocalCacheExpiration` (1 minute) controls the in-memory L1 tier of `HybridCache`.
- **`true`:** the cache entry lifetime follows the token's actual expiration (`expires_in` minus `CacheLifetimeBuffer`). The library uses the first token response to learn the real lifetime and sets later cache entries to match. `DefaultCacheLifetime` is only used for the first request, before the expiry is known.

```csharp
builder.Services.AddClientCredentialsTokenManagement(options =>
{
    options.UseCacheAutoTuning = true;  // opt in
    options.CacheLifetimeBuffer = 60;
});
```

On v4.3+ you can override it per client:

```csharp
builder.Services.AddClientCredentialsTokenManagement()
    .AddClient("api", c => { /* ... */ })
    .ConfigureClientCache("api", cache => cache.UseCacheAutoTuning = false);
```

Any per-client property you leave `null` falls back to the global options.
