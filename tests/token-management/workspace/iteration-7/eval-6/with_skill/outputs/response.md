# Redis + 120 s buffer + encrypted cached tokens (v4)

v4 caches client credentials tokens in **HybridCache**. Registering a Redis `IDistributedCache` makes HybridCache use it automatically as its L2 tier. You don't need `AddDistributedMemoryCache()`; that was v3.

```bash
dotnet add package Microsoft.Extensions.Caching.StackExchangeRedis
dotnet add package Microsoft.Extensions.Caching.Hybrid
```

## Program.cs

```csharp
using System.Buffers;
using System.Text.Json;
using Duende.AccessTokenManagement;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.Extensions.Caching.Hybrid;
using StackExchange.Redis;

var builder = WebApplication.CreateBuilder(args);
var redisConn = builder.Configuration.GetConnectionString("Redis")!; // redis.example.com:6379

// L2 distributed cache
builder.Services.AddStackExchangeRedisCache(o =>
{
    o.Configuration = redisConn;
    o.InstanceName = "webapp:";
});

// Data Protection keys must be shared by all instances, or other nodes can't decrypt
var redis = ConnectionMultiplexer.Connect(redisConn);
builder.Services.AddDataProtection()
    .SetApplicationName("webapp")
    .PersistKeysToStackExchangeRedis(redis, "webapp-DataProtection-Keys"); // Microsoft.AspNetCore.DataProtection.StackExchangeRedis

// HybridCache with an encrypting serializer for ClientCredentialsToken
builder.Services.AddHybridCache()
    .AddSerializer<ClientCredentialsToken, EncryptedHybridCacheSerializer>();

builder.Services.AddClientCredentialsTokenManagement(options =>
{
    options.CacheLifetimeBuffer = 120;          // refresh tokens 120 s before they expire
    options.CacheKeyPrefix = "WebApp.ATM::";    // keeps keys separate in the shared Redis
})
.AddClient(ClientCredentialsClientName.Parse("catalog.client"), c =>
{
    c.TokenEndpoint = new Uri("https://sts.example.com/connect/token");
    c.ClientId = ClientId.Parse("webapp");
    c.ClientSecret = ClientSecret.Parse(builder.Configuration["IdentityServer:ClientSecret"]!);
    c.Scope = Scope.Parse("catalog");
});

builder.Services.AddClientCredentialsHttpClient("catalog",
    ClientCredentialsClientName.Parse("catalog.client"),
    c => c.BaseAddress = new Uri(builder.Configuration["Apis:CatalogApi"]!));

var app = builder.Build();
app.Run();

public sealed class EncryptedHybridCacheSerializer : IHybridCacheSerializer<ClientCredentialsToken>
{
    private readonly IDataProtector _protector;

    public EncryptedHybridCacheSerializer(IDataProtectionProvider provider)
        => _protector = provider.CreateProtector("ClientCredentialsToken");

    public ClientCredentialsToken Deserialize(ReadOnlySequence<byte> source)
    {
        var unprotected = _protector.Unprotect(source.ToArray());
        return JsonSerializer.Deserialize<ClientCredentialsToken>(unprotected)!;
    }

    public void Serialize(ClientCredentialsToken value, IBufferWriter<byte> target)
    {
        var json = JsonSerializer.SerializeToUtf8Bytes(value);
        target.Write(_protector.Protect(json));
    }
}
```

## Notes
- **Buffer:** use a positive value, never 0. A 120 s buffer means a token is never served in its last 2 minutes.
- **Shared keys:** every instance must use the same Data Protection key ring and application name. Otherwise `Unprotect` fails on other nodes.
- **Isolation:** to use a separate HybridCache for this library only, register a keyed one: `services.AddKeyedSingleton<HybridCache>(ServiceProviderKeys.ClientCredentialsTokenCache, ...)`.
- **Other options:** `UseCacheAutoTuning` (default `false`) and `LocalCacheExpiration` (1 minute, the in-memory L1 tier) are also available.
- **User tokens:** these live in the auth cookie or `IUserTokenStore`, not in this cache.
- **Redis security:** secure the Redis connection (TLS and a password) as well.
