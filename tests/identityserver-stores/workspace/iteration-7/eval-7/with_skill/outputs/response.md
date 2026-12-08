# Dedicated token cleanup worker

## Web node: disable cleanup

```csharp
var connectionString = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    .AddConfigurationStore(options =>
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly)))
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly));

        options.EnableTokenCleanup = false; // cleanup runs in the dedicated worker
    });
```

## Worker: `TokenCleanupWorker`

The worker host registers the operational store too (that's what registers `TokenCleanupService` and `PersistedGrantDbContext`), but keeps the built-in hosted cleanup off and drives it itself.

```csharp
using Duende.IdentityServer.EntityFramework;   // TokenCleanupService
using Microsoft.Extensions.Hosting;

public sealed class TokenCleanupWorker : BackgroundService
{
    private static readonly TimeSpan Interval = TimeSpan.FromHours(2);

    private readonly IServiceScopeFactory _scopeFactory;
    private readonly ILogger<TokenCleanupWorker> _logger;

    public TokenCleanupWorker(IServiceScopeFactory scopeFactory, ILogger<TokenCleanupWorker> logger)
    {
        _scopeFactory = scopeFactory;
        _logger = logger;
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(Interval);
        do
        {
            try
            {
                // TokenCleanupService depends on the scoped DbContext: resolve per run
                await using var scope = _scopeFactory.CreateAsyncScope();
                var cleanup = scope.ServiceProvider.GetRequiredService<TokenCleanupService>();
                await cleanup.CleanupGrantsAsync(stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Token cleanup failed");
            }
        }
        while (await timer.WaitForNextTickAsync(stoppingToken));
    }
}
```

Worker `Program.cs`:

```csharp
var builder = Host.CreateApplicationBuilder(args);
var connectionString = builder.Configuration.GetConnectionString("IdentityServer");

builder.Services.AddIdentityServer()
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString);
        options.EnableTokenCleanup = false;     // we schedule it ourselves
        options.TokenCleanupBatchSize = 100;
        options.RemoveConsumedTokens = true;    // optional: also purge consumed grants
    });

builder.Services.AddHostedService<TokenCleanupWorker>();

builder.Build().Run();
```

Notes:
- Run exactly **one** worker instance, so there are no delete races between nodes (which is the point vs. `FuzzTokenCleanupStart`).
- On v7, `CleanupGrantsAsync()` takes no `CancellationToken`.
- Cleanup removes expired grants, device codes, PAR entries and server-side sessions; consumed tokens only when `RemoveConsumedTokens = true`.
- The worker must use the same Data Protection/DB settings only for DB access; it doesn't decrypt grants, but share config anyway for consistency.
