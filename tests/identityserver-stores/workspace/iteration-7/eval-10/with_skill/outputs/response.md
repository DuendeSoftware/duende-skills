# High-traffic operational store cleanup + `identity_ops` schema

```csharp
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    .AddConfigurationStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    .AddOperationalStore(options =>
    {
        options.DefaultSchema = "identity_ops";
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql =>
            {
                sql.MigrationsAssembly(migrationsAssembly);
                sql.MigrationsHistoryTable("__OperationalMigrationsHistory", "identity_ops");
            });

        options.EnableTokenCleanup = true;
        options.TokenCleanupInterval = 900;      // seconds = 15 minutes
        options.TokenCleanupBatchSize = 500;     // rows removed per batch (default 100)
        options.RemoveConsumedTokens = true;     // required, or consumed tokens are never removed
        options.ConsumedTokenCleanupDelay = 600; // seconds = 10 minute grace period
        options.FuzzTokenCleanupStart = true;    // random first run so 3 nodes don't collide (default true)
    })
    .AddConfigurationStoreCache();

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

Notes:
- Intervals and delays are in **seconds**.
- `FuzzTokenCleanupStart` only randomises the *first* run within the interval; after that each node runs every 15 min, so the 3 instances stay staggered. If you still see deadlocks/contention, disable cleanup on the web nodes and run it in a single dedicated worker.
- The schema is baked into migrations — generate them after setting `DefaultSchema`:
  ```shell
  dotnet ef migrations add InitialOperational -c PersistedGrantDbContext -o Data/Migrations/IdentityServer/OperationalDb
  ```
  If tables already exist in `dbo`, the migration will move them (`EnsureSchema` + `RenameTable`) — review the script before running it in production.
- Make sure there's an index on `Expiration` and `ConsumedTime` (the default EF model has them) for efficient batch deletes.
