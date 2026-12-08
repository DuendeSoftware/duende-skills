# Server-side sessions on the EF operational store + consumed-token cleanup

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
    .AddServerSideSessions()          // enables the feature; must be called
    .AddOperationalStore(options =>   // provides IServerSideSessionStore (ServerSideSessions table)
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly));

        options.EnableTokenCleanup = true;        // also removes expired server-side sessions
        options.TokenCleanupInterval = 3600;      // seconds
        options.RemoveConsumedTokens = true;      // not on by default!
        options.ConsumedTokenCleanupDelay = 300;  // seconds after consumption before deletion
    });

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

Key points:
- `AddServerSideSessions()` is required; without it session data stays in the cookie and the `ServerSideSessions` table is never used. Call it before/alongside `AddOperationalStore()`.
- `EnableTokenCleanup = true` alone only deletes **expired** records. Consumed one-time grants (used auth codes, one-time refresh tokens) are soft-deleted via `ConsumedTime` and are only removed when `RemoveConsumedTokens = true`. They are then deleted once `ConsumedTime + 300s < now`, which leaves a 5-minute window for replay detection / grace handling.
- Make sure your migrations include the `ServerSideSessions` table (it's part of `PersistedGrantDbContext`):
  ```shell
  dotnet ef migrations add AddServerSideSessions -c PersistedGrantDbContext -o Data/Migrations/IdentityServer/OperationalDb
  ```
- Optional session tuning: `options.ServerSideSessions.UserDisplayNameClaimType`, `RemoveExpiredSessions`, `ExpiredSessionsTriggerBackchannelLogout` on `AddIdentityServer(options => ...)`.
