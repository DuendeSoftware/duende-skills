Create a worker project (e.g. `MigrationService`) that applies EF migrations (and optionally seeds) and then exits. Then in the AppHost use `WaitForCompletion`:

```csharp
var builder = DistributedApplication.CreateBuilder(args);

var sql = builder.AddSqlServer("sql").WithLifetime(ContainerLifetime.Persistent);
var identityDb = sql.AddDatabase("identityserverdb");

var migrations = builder.AddProject<Projects.MigrationService>("migrations")
    .WithReference(identityDb)
    .WaitFor(identityDb);

var identityServer = builder.AddProject<Projects.IdentityServer>("identityserver")
    .WithReference(identityDb)
    .WaitForCompletion(migrations);   // starts only after migrations exit with code 0

var api = builder.AddProject<Projects.WeatherApi>("weatherapi")
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"))
    .WaitFor(identityServer);

builder.AddProject<Projects.WebApp>("webapp")
    .WithReference(api)
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"))
    .WaitFor(identityServer);

builder.Build().Run();
```
Add `<ProjectReference Include="..\MigrationService\MigrationService.csproj" />` to AppHost.csproj.

Migration worker:
```csharp
// Program.cs
var builder = Host.CreateApplicationBuilder(args);
builder.AddServiceDefaults();
var cs = builder.Configuration.GetConnectionString("identityserverdb");
var asm = typeof(Program).Assembly.GetName().Name; // or IdentityServer's migrations assembly
builder.Services.AddDbContext<ConfigurationDbContext>(o => o.UseSqlServer(cs, s => s.MigrationsAssembly(asm)));
builder.Services.AddDbContext<PersistedGrantDbContext>(o => o.UseSqlServer(cs, s => s.MigrationsAssembly(asm)));
builder.Services.AddSingleton(new ConfigurationStoreOptions());
builder.Services.AddSingleton(new OperationalStoreOptions());
builder.Services.AddHostedService<Worker>();
builder.Build().Run();

public class Worker(IServiceProvider sp, IHostApplicationLifetime lifetime) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken ct)
    {
        try
        {
            using var scope = sp.CreateScope();
            await scope.ServiceProvider.GetRequiredService<PersistedGrantDbContext>().Database.MigrateAsync(ct);
            await scope.ServiceProvider.GetRequiredService<ConfigurationDbContext>().Database.MigrateAsync(ct);
            // optional: seed clients/resources
        }
        catch { Environment.ExitCode = 1; throw; }
        finally { lifetime.StopApplication(); }
    }
}
```
Key points: `WaitFor(identityDb)` ensures SQL is ready; `WaitForCompletion` requires a successful exit (non-zero exit blocks IdentityServer); remove migration-on-startup code from IdentityServer so replicas don't race. Wrap migration in an execution strategy/retry for transient SQL errors.
