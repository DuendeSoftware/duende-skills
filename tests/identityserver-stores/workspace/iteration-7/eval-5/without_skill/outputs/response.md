# Redis distributed caching for the EF configuration store

Add the package: `dotnet add package Microsoft.Extensions.Caching.StackExchangeRedis`.

IdentityServer's store caching uses `ICache<T>`. By default that's `DefaultCache<T>`, which is backed by `IMemoryCache`, so each node keeps its own cache. To share the cache across nodes, register a Redis `IDistributedCache` and an `ICache<T>` that uses it.

## Program.cs

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var cs = builder.Configuration.GetConnectionString("IdentityServer")!;
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddStackExchangeRedisCache(o =>
{
    o.Configuration = builder.Configuration["Redis:ConnectionString"];
    o.InstanceName = "idsrv:";
});

builder.Services.AddIdentityServer(options =>
    {
        options.Caching.ClientStoreExpiration = TimeSpan.FromMinutes(10);
        options.Caching.ResourceStoreExpiration = TimeSpan.FromMinutes(10);
        options.Caching.CorsExpiration = TimeSpan.FromMinutes(10);
    })
    .AddConfigurationStore(o =>
        o.ConfigureDbContext = b => b.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly)))
    .AddOperationalStore(o =>
        o.ConfigureDbContext = b => b.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly)))
    .AddConfigurationStoreCache();

// Replace the in-memory ICache<T> with a distributed one
builder.Services.AddSingleton(typeof(ICache<>), typeof(DistributedCache<>));

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

## DistributedCache<T>

```csharp
using System.Text.Json;
using Duende.IdentityServer.Services;
using Microsoft.Extensions.Caching.Distributed;

public class DistributedCache<T> : ICache<T> where T : class
{
    private readonly IDistributedCache _cache;
    private static readonly string Prefix = typeof(T).FullName + ":";

    public DistributedCache(IDistributedCache cache) => _cache = cache;

    public async Task<T?> GetAsync(string key)
    {
        var bytes = await _cache.GetAsync(Prefix + key);
        return bytes is null ? null : JsonSerializer.Deserialize<T>(bytes);
    }

    public Task SetAsync(string key, T item, TimeSpan expiration) =>
        _cache.SetAsync(Prefix + key, JsonSerializer.SerializeToUtf8Bytes(item),
            new DistributedCacheEntryOptions { AbsoluteExpirationRelativeToNow = expiration });

    public async Task<T> GetOrAddAsync(string key, TimeSpan duration, Func<Task<T>> get)
    {
        var item = await GetAsync(key);
        if (item is null)
        {
            item = await get();
            if (item is not null) await SetAsync(key, item, duration);
        }
        return item!;
    }

    public Task RemoveAsync(string key) => _cache.RemoveAsync(Prefix + key);
}
```

Notes:
- Check the `ICache<T>` signatures for your exact IdentityServer version. v8 may add `CancellationToken` parameters and other members, so adjust them to match.
- Make sure the models serialise cleanly. `Client`, `Resources` and `ApiScope` are plain POCOs, but `Secret` values and claims need to round-trip. Test this.
- Invalidating the cache: after you edit clients in the database, call `RemoveAsync` for the affected key, or wait up to 10 minutes. With Redis, removing the key once clears it for every node.
