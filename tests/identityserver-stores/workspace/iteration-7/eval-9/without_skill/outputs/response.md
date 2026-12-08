# Registering custom Redis operational stores

Don't call `AddOperationalStore()` (the EF one). Register your implementations instead:

```csharp
using Duende.IdentityServer.Models;
using StackExchange.Redis;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddSingleton<IConnectionMultiplexer>(_ =>
    ConnectionMultiplexer.Connect(builder.Configuration["Redis:ConnectionString"]!));

builder.Services.AddIdentityServer()
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddPersistedGrantStore<RedisPersistedGrantStore>()
    .AddDeviceFlowStore<RedisDeviceFlowStore>();

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

`AddPersistedGrantStore<T>()` and `AddDeviceFlowStore<T>()` replace the default in-memory `IPersistedGrantStore` and `IDeviceFlowStore` registrations. This is equivalent to:

```csharp
builder.Services.AddTransient<IPersistedGrantStore, RedisPersistedGrantStore>();
builder.Services.AddTransient<IDeviceFlowStore, RedisDeviceFlowStore>();
```

The builder methods are preferred, because the ordering relative to `AddIdentityServer()` doesn't matter with them.

## Skeleton

```csharp
public class RedisPersistedGrantStore(IConnectionMultiplexer redis) : IPersistedGrantStore
{
    private IDatabase Db => redis.GetDatabase();

    public async Task StoreAsync(PersistedGrant grant /*, CancellationToken ct in v8 */)
    {
        var ttl = grant.Expiration.HasValue ? grant.Expiration.Value - DateTime.UtcNow : (TimeSpan?)null;
        await Db.StringSetAsync($"grant:{grant.Key}", JsonSerializer.Serialize(grant), ttl);
        // also maintain secondary index sets for subject/session/client lookups
    }
    // GetAsync, GetAllAsync(PersistedGrantFilter), RemoveAsync, RemoveAllAsync ...
}
```

Things to keep in mind:
- **Expiration:** use Redis TTLs on the keys. There's no EF token cleanup job, so nothing else will purge expired data.
- **Filtering:** `GetAllAsync`/`RemoveAllAsync` filter by SubjectId, SessionId, ClientId and Type. Keep secondary index sets (for example, `sub:{subjectId}` → grant keys) and clean them up as well.
- **Device flow:** index by both device code and user code. `UpdateByUserCodeAsync` and `RemoveByDeviceCodeAsync` have to keep both in sync.
- **Consumed tokens:** keep `ConsumedTime` so one-time refresh token replay detection still works.
- **Persistence:** turn on Redis persistence (AOF/RDB). Otherwise a restart loses every refresh token and consent.
- If you also use server-side sessions or automatic key management, `IServerSideSessionStore` and `ISigningKeyStore` need separate implementations, since they're also part of the operational data.
