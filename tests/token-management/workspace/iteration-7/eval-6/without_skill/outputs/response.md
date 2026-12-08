# Redis + encrypted token cache

Add `Microsoft.Extensions.Caching.StackExchangeRedis`.

```csharp
using Duende.AccessTokenManagement;
using Microsoft.AspNetCore.DataProtection;
using StackExchange.Redis;

var builder = WebApplication.CreateBuilder(args);

var redis = ConnectionMultiplexer.Connect(builder.Configuration.GetConnectionString("Redis")!);

// Shared keys across instances, so every node can decrypt
builder.Services.AddDataProtection()
    .SetApplicationName("webapp")
    .PersistKeysToStackExchangeRedis(redis, "webapp-dp-keys");

builder.Services.AddStackExchangeRedisCache(o =>
{
    o.ConnectionMultiplexerFactory = () => Task.FromResult<IConnectionMultiplexer>(redis);
    o.InstanceName = "webapp:";
});

builder.Services.AddClientCredentialsTokenManagement(options =>
    {
        options.CacheLifetimeBuffer = 120; // seconds before expiry to treat token as expired
        options.CacheKeyPrefix = "webapp-atm::";
    })
    .AddClient(ClientCredentialsClientName.Parse("catalog.client"), c =>
    {
        c.TokenEndpoint = new Uri("https://sts.example.com/connect/token");
        c.ClientId = ClientId.Parse("webapp");
        c.ClientSecret = ClientSecret.Parse("secret");
        c.Scope = Scope.Parse("catalog");
    });

// Encrypt cached tokens: replace the serializer/cache with a protecting one
builder.Services.AddSingleton<IClientCredentialsTokenCache, ProtectedTokenCache>();
```

v4 caches through `HybridCache`, which uses the registered `IDistributedCache` (Redis) as L2. For encryption, implement a cache decorator that protects values with `IDataProtector`:

```csharp
public class ProtectedTokenCache(IDistributedCache cache, IDataProtectionProvider dp) : IClientCredentialsTokenCache
{
    private readonly IDataProtector _p = dp.CreateProtector("ATM.ClientCredentialsTokens");
    // Get: read bytes -> _p.Unprotect -> deserialize ClientCredentialsToken
    // Set: serialize -> _p.Protect -> cache.SetAsync with expiration = expires_in - buffer
    // Delete: cache.RemoveAsync
}
```

(Check the exact `IClientCredentialsTokenCache` signature in your v4 version; alternatively register a custom `IHybridCacheSerializer<ClientCredentialsToken>` that wraps protect/unprotect.)

Notes: use a unique key prefix since Redis is shared; Data Protection keys must be shared and persisted across instances, otherwise other nodes can't decrypt.
