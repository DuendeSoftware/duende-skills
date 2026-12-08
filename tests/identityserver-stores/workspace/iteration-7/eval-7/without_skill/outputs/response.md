# Dedicated token cleanup worker

## Web node: disable cleanup

```csharp
builder.Services.AddIdentityServer()
    .AddConfigurationStore(o =>
        o.ConfigureDbContext = b => b.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly)))
    .AddOperationalStore(o =>
    {
        o.ConfigureDbContext = b => b.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly));
        o.EnableTokenCleanup = false; // handled by the worker
    });
```

## Worker project (Microsoft.NET.Sdk.Worker)

Reference `Duende.IdentityServer.EntityFramework` and `Microsoft.EntityFrameworkCore.SqlServer`.

```csharp
// Program.cs
using Microsoft.EntityFrameworkCore;

var builder = Host.CreateApplicationBuilder(args);
var cs = builder.Configuration.GetConnectionString("IdentityServer")!;

// Registers PersistedGrantDbContext, TokenCleanupService and related services
builder.Services.AddIdentityServer()
    .AddOperationalStore(o =>
    {
        o.ConfigureDbContext = b => b.UseSqlServer(cs);
        o.EnableTokenCleanup = false; // we drive it ourselves, so no built-in hosted service
        o.RemoveConsumedTokens = true;
        o.TokenCleanupBatchSize = 100;
    });

builder.Services.AddHostedService<TokenCleanupWorker>();

builder.Build().Run();
```

```csharp
// TokenCleanupWorker.cs
using Duende.IdentityServer.EntityFramework;

public class TokenCleanupWorker : BackgroundService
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
                using var scope = _scopeFactory.CreateScope();
                var cleanup = scope.ServiceProvider.GetRequiredService<TokenCleanupService>();
                await cleanup.RemoveExpiredGrantsAsync(stoppingToken);
                _logger.LogInformation("Token cleanup completed");
            }
            catch (Exception ex) when (ex is not OperationCanceledException)
            {
                _logger.LogError(ex, "Token cleanup failed");
            }
        }
        while (await timer.WaitForNextTickAsync(stoppingToken));
    }
}
```

Notes:
- `TokenCleanupService` is scoped (it uses the DbContext), so resolve it from a new scope each cycle.
- In older versions, `RemoveExpiredGrantsAsync` has no `CancellationToken` parameter. Drop the argument if it won't compile against your version.
- Run a single instance of the worker so cleanups don't overlap.
