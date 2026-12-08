# Migrating ICache<Client> to v8

The `ICache<T>` abstraction from v7 changes in v8. IdentityServer's caching is now built on .NET's `HybridCache` (from `Microsoft.Extensions.Caching.Hybrid`) instead of its own `ICache<T>`/`DefaultCache<T>`, and cache operations take a `CancellationToken`.

## Recommended approach
Remove the custom `ICache<Client>` class and use the built-in caching decorator:

```csharp
builder.Services.AddIdentityServer(o =>
{
    o.Caching.ClientStoreExpiration = TimeSpan.FromMinutes(5);
})
    .AddClientStore<CustomClientStore>()
    .AddClientStoreCache<CustomClientStore>();
```

To control the cache backend (for example Redis as the L2 cache), configure `HybridCache` / `IDistributedCache`:

```csharp
builder.Services.AddStackExchangeRedisCache(o => o.Configuration = "...");
builder.Services.AddHybridCache();
```

## If you still need a custom cache
Implement the v8 interface. It has async methods that take a `CancellationToken`:

```csharp
public class CustomClientCache : ICache<Client>
{
    public Task<Client?> GetOrAddAsync(string key, TimeSpan duration,
        Func<CancellationToken, Task<Client?>> factory, CancellationToken ct) => factory(ct);
    public Task SetAsync(string key, Client item, TimeSpan expiration, CancellationToken ct) => Task.CompletedTask;
    public Task<Client?> GetAsync(string key, CancellationToken ct) => Task.FromResult<Client?>(null);
    public Task RemoveAsync(string key, CancellationToken ct) => Task.CompletedTask;
}
```

## Lifetime
Register caches as **singletons**, not transient. A transient cache loses its state on every resolve and caches nothing:

```csharp
builder.Services.AddSingleton<ICache<Client>, CustomClientCache>();
```

Check the exact v8 signatures against the release notes and fix any compiler errors that remain.
