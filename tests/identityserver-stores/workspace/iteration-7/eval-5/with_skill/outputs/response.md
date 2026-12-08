# Redis-backed configuration store caching for 4 nodes

In IdentityServer v8, `AddConfigurationStoreCache()` uses Microsoft `HybridCache`. HybridCache uses `IMemoryCache` as L1 and any registered `IDistributedCache` as L2, so registering the Redis distributed cache makes the cache shared across nodes.

Add the package:

```shell
dotnet add package Microsoft.Extensions.Caching.StackExchangeRedis
```

`Program.cs`:

```csharp
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

// L2 distributed cache shared by all nodes
builder.Services.AddStackExchangeRedisCache(options =>
{
    options.Configuration = builder.Configuration["Redis:ConnectionString"];
    options.InstanceName = "identityserver:";
});
builder.Services.AddHybridCache();

builder.Services.AddIdentityServer(options =>
    {
        options.Caching.ClientStoreExpiration = TimeSpan.FromMinutes(10);
        options.Caching.ResourceStoreExpiration = TimeSpan.FromMinutes(10);
        options.Caching.CorsExpiration = TimeSpan.FromMinutes(10);
    })
    .AddConfigurationStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly));
        options.EnableTokenCleanup = true;
    })
    .AddConfigurationStoreCache(); // wraps EF config stores with HybridCache (now Redis-backed)

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

Caveats:
- HybridCache keeps a per-node L1 in-memory copy; after a client/resource update, nodes can serve the stale L1 value until it expires. There's no built-in invalidation webhook — evict the entry explicitly (HybridCache `RemoveAsync` on the keyed `ServiceProviderKeys.ConfigurationStoreCache` instance) or accept up to 10 minutes of staleness. Optionally give L1 a shorter `LocalCacheExpiration` via `AddHybridCache(o => o.DefaultEntryOptions = ...)`.
- With 4 nodes, also share ASP.NET Core Data Protection keys (and use the EF operational store for signing keys) so all nodes can read grants/keys.
- On v7 (no HybridCache), you'd instead register an `ICache<T>` implementation backed by `IDistributedCache`.
