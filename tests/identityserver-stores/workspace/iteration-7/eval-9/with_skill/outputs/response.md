# Registering custom Redis operational stores

Don't call `AddOperationalStore()` (that registers the EF implementations). Register your own implementations of the store interfaces in DI instead.

```csharp
using Duende.IdentityServer.Stores;
using StackExchange.Redis;

var builder = WebApplication.CreateBuilder(args);

// Shared Redis connection (singleton, thread-safe)
builder.Services.AddSingleton<IConnectionMultiplexer>(_ =>
    ConnectionMultiplexer.Connect(builder.Configuration["Redis:ConnectionString"]!));

builder.Services.AddIdentityServer()
    .AddInMemoryClients(Config.Clients)            // or your configuration store
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddPersistedGrantStore<RedisPersistedGrantStore>()
    .AddDeviceFlowStore<RedisDeviceFlowStore>();

// Equivalent, registering directly against the interfaces:
// builder.Services.AddTransient<IPersistedGrantStore, RedisPersistedGrantStore>();
// builder.Services.AddTransient<IDeviceFlowStore, RedisDeviceFlowStore>();

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

Skeleton for the persisted grant store (v8 signatures with `CancellationToken`; drop them on v7):

```csharp
public sealed class RedisPersistedGrantStore(IConnectionMultiplexer mux) : IPersistedGrantStore
{
    private readonly IDatabase _redis = mux.GetDatabase();

    public async Task StoreAsync(PersistedGrant grant, CancellationToken ct = default)
    {
        var json = JsonSerializer.Serialize(grant);
        TimeSpan? ttl = grant.Expiration is { } exp ? exp - DateTime.UtcNow : null;
        await _redis.StringSetAsync($"grant:{grant.Key}", json, ttl);
        if (grant.SubjectId is not null)
            await _redis.SetAddAsync($"grants:sub:{grant.SubjectId}", grant.Key); // secondary index for filters
    }

    public async Task<PersistedGrant?> GetAsync(string key, CancellationToken ct = default)
    {
        var v = await _redis.StringGetAsync($"grant:{key}");
        return v.IsNull ? null : JsonSerializer.Deserialize<PersistedGrant>(v!);
    }

    public Task<IEnumerable<PersistedGrant>> GetAllAsync(PersistedGrantFilter filter, CancellationToken ct = default)
        => /* look up via subject index, then filter by SessionId/ClientId(s)/Type(s) */ throw new NotImplementedException();

    public Task RemoveAsync(string key, CancellationToken ct = default)
        => _redis.KeyDeleteAsync($"grant:{key}");

    public Task RemoveAllAsync(PersistedGrantFilter filter, CancellationToken ct = default)
        => /* via subject index */ throw new NotImplementedException();
}
```

`RedisDeviceFlowStore` implements `IDeviceFlowStore`: `StoreDeviceAuthorizationAsync(deviceCode, userCode, data)`, `FindByUserCodeAsync`, `FindByDeviceCodeAsync`, `UpdateByUserCodeAsync`, `RemoveByDeviceCodeAsync` — keep two keys (device code and user code) pointing at the same data, with a TTL from `data.Lifetime`.

Things you take on by leaving the EF operational store:
- **Cleanup:** EF's `TokenCleanupService` doesn't apply; use Redis TTLs for expiration. Consumed grants (`ConsumedTime` set) are kept until TTL — honor them, don't delete on consume.
- **Data protection:** the grant `Data` payload is already protected by IdentityServer; just store it. Share Data Protection keys across nodes.
- **Other operational stores:** signing keys (`ISigningKeyStore`, otherwise file system default), server-side sessions and PAR (`IPushedAuthorizationRequestStore`) still need a store if you use them; register custom ones too.
- Make `GetAllAsync`/`RemoveAllAsync` work properly — they back grant management, logout and revocation.
