# Server-side sessions on the EF operational store + consumed token cleanup

```csharp
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("IdentityServer")
    ?? throw new InvalidOperationException("Missing ConnectionStrings:IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer(options =>
    {
        // optional: periodic expired-session cleanup
        options.ServerSideSessions.RemoveExpiredSessions = true;
        options.ServerSideSessions.RemoveExpiredSessionsFrequency = TimeSpan.FromMinutes(10);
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
        options.RemoveConsumedTokens = true;
        options.ConsumedTokenCleanupDelay = 300; // seconds
    })
    .AddServerSideSessions(); // uses the EF IServerSideSessionStore registered by AddOperationalStore

var app = builder.Build();

app.UseIdentityServer();

app.MapGet("/", () => "IdentityServer is running");

app.Run();
```

Notes:
- `AddServerSideSessions()` must come after `AddOperationalStore()`. The operational store registers the EF-backed `IServerSideSessionStore` (the `ServerSideSessions` table in `PersistedGrantDbContext`).
- Server-side sessions are a Business/Enterprise license feature.
- If your existing migrations predate the `ServerSideSessions` table, add a migration:
  ```bash
  dotnet ef migrations add AddServerSideSessions -c PersistedGrantDbContext
  dotnet ef database update -c PersistedGrantDbContext
  ```
- `ConsumedTokenCleanupDelay` keeps consumed grants (for example, one-time-use refresh tokens) for 5 minutes before deleting them, so replay detection still works during that window.
