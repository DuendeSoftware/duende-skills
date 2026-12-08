# High-traffic operational store configuration

```csharp
using Microsoft.EntityFrameworkCore;

var connectionString = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    .AddOperationalStore(options =>
    {
        options.DefaultSchema = "identity_ops";

        options.ConfigureDbContext = b => b.UseSqlServer(connectionString, sql =>
        {
            sql.MigrationsAssembly(migrationsAssembly);
            sql.MigrationsHistoryTable("__EFMigrationsHistory", "identity_ops");
        });

        // Token cleanup
        options.EnableTokenCleanup = true;
        options.TokenCleanupInterval = 900;        // 15 minutes (seconds)
        options.TokenCleanupBatchSize = 500;       // rows per batch
        options.RemoveConsumedTokens = true;
        options.ConsumedTokenCleanupDelay = 600;   // 10 minutes grace (seconds)
        options.FuzzTokenCleanupStart = true;      // random initial delay per instance
    });
```

Notes:
- `FuzzTokenCleanupStart` delays the first run by a random fraction of the interval, so your 3 instances don't all hit the database at once. Each instance still runs cleanup; deletes are idempotent, but if contention becomes an issue, consider running cleanup on just one node or a separate worker.
- `ConsumedTokenCleanupDelay` keeps consumed tokens (e.g. rotated refresh tokens) for a short window so retries/replay detection still work.
- Create the migration after setting the schema so tables are generated in `identity_ops`:

```bash
dotnet ef migrations add InitialPersistedGrant -c PersistedGrantDbContext -o Data/Migrations/PersistedGrant
dotnet ef database update -c PersistedGrantDbContext
```

- Add an index-friendly setup: the default schema already indexes `Expiration` and `ConsumedTime` on `PersistedGrants`.
