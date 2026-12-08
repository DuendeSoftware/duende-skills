# Migrating `ICache<Client>` to `HybridCache` in v8

v8 removes `ICache<T>` completely. IdentityServer now uses Microsoft's **`HybridCache`** (`Microsoft.Extensions.Caching.Hybrid`). The caching layer for the configuration stores is exposed as a **keyed service** with the key `"ConfigurationStoreCache"` (constant: `ServiceProviderKeys.ConfigurationStoreCache`). `CachingOptions.CacheLockTimeout` is also obsolete.

## 1. Delete the custom `ICache<Client>` class and its registration

```csharp
// ❌ remove: the interface doesn't exist in v8
builder.Services.AddTransient<ICache<Client>, CustomClientCache>();
public class CustomClientCache : ICache<Client> { ... }
```

Your v7 cache was transient and just passed calls through (`factory()`), so it never actually cached anything. If that was intentional ("no caching"), delete it and don't call `AddClientStoreCache`. If you do want client caching, use the built-in caching store. IdentityServer creates the `HybridCache` for you:

```csharp
builder.Services.AddIdentityServer()
    .AddClientStore<CustomClientStore>()
    .AddClientStoreCache<CustomClientStore>()   // backed by keyed HybridCache in v8
    ...;

// expiration is still configured through options
builder.Services.Configure<IdentityServerOptions>(o =>
    o.Caching.ClientStoreExpiration = TimeSpan.FromMinutes(5));
```

Don't register `HybridCache` as transient. It is a singleton-style service, and IdentityServer registers the keyed instance itself.

## 2. If your own code used the cache directly

```csharp
// ❌ v7
public class ClientLookup(ICache<Client> cache, IClientStore store)
{
    public Task<Client?> GetAsync(string id) =>
        cache.GetOrAddAsync(id, TimeSpan.FromMinutes(5), () => store.FindClientByIdAsync(id));
}

// ✅ v8
using Microsoft.Extensions.Caching.Hybrid;

public class ClientLookup(
    [FromKeyedServices("ConfigurationStoreCache")] HybridCache cache,
    IClientStore store)
{
    public async Task<Client?> GetAsync(string id, CancellationToken ct) =>
        await cache.GetOrCreateAsync(
            $"client:{id}",
            async token => await store.FindClientByIdAsync(id, token),
            new HybridCacheEntryOptions { Expiration = TimeSpan.FromMinutes(5) },
            cancellationToken: ct);
}
```

How the v7 calls map to `HybridCache`:

| v7 `ICache<T>` | v8 `HybridCache` |
|---|---|
| `GetOrAddAsync(key, duration, factory)` | `GetOrCreateAsync(key, factory(ct), new HybridCacheEntryOptions { Expiration = duration }, cancellationToken: ct)` |
| `SetAsync(key, item, expiration)` | `SetAsync(key, item, options, cancellationToken: ct)` |
| `RemoveAsync(key)` | `RemoveAsync(key, ct)` |
| `GetAsync(key)` | no direct equivalent: use `GetOrCreateAsync` |

## Pitfalls

- **Use the key.** Injecting plain `HybridCache` without `[FromKeyedServices("ConfigurationStoreCache")]` gives you a *different* instance from the one IdentityServer's stores use.
- Pass the `CancellationToken` through to the factory. v8 added `ct` to every async store method, including `IClientStore.FindClientByIdAsync(clientId, ct)`.
- Stop using `CacheLockTimeout`. HybridCache already prevents duplicate concurrent loads of the same key (stampede protection).
- If you want a distributed L2 cache, register an `IDistributedCache` (Redis, for example). HybridCache picks it up.

## Rest of the upgrade

Target `net10.0`, update the `Duende.*` packages to the latest stable 8.x, and replace `IClock` with `TimeProvider`. Your `IClientStore` also needs `CancellationToken` parameters and a new `GetAllClientsAsync`. Run the EF migrations as well.
