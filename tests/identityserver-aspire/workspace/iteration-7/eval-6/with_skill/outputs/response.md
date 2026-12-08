# Migration runner before IdentityServer

## AppHost `Program.cs`

```csharp
var builder = DistributedApplication.CreateBuilder(args);

var sqlServer = builder.AddSqlServer("sql");
var identityDb = sqlServer.AddDatabase("identitydb");

// 1. Migrations run once SQL Server is up
var migrations = builder.AddProject<Projects.MigrationRunner>("migrations")
    .WithReference(identityDb)
    .WaitFor(sqlServer);

// 2. IdentityServer starts after migrations have finished
var identityServer = builder.AddProject<Projects.IdentityServer>("identity-server")
    .WithReference(identityDb)
    .WaitForCompletion(migrations);   // migration runner exits; wait for successful completion

// 3. Clients/APIs wait for IdentityServer
var api = builder.AddProject<Projects.WeatherApi>("weather-api")
    .WithReference(identityServer)
    .WaitFor(identityServer)
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"));

var webApp = builder.AddProject<Projects.WebApp>("web-app")
    .WithReference(identityServer)
    .WaitFor(identityServer)
    .WithReference(api)
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"));

builder.Build().Run();
```

Flow: `sql ─► migrations ─► identity-server ─► weather-api / web-app`

Because the runner is a run-to-completion process, `WaitForCompletion(migrations)` is the right call (it waits for exit code 0; a failed migration blocks IdentityServer). `WaitFor(migrations)` waits for running/healthy instead. Add `<ProjectReference Include="..\MigrationRunner\MigrationRunner.csproj" />` to the AppHost.

## Migration runner (`Program.cs`)

```csharp
var builder = Host.CreateApplicationBuilder(args);
builder.AddServiceDefaults();

var cs = builder.Configuration.GetConnectionString("identitydb"); // from WithReference(identityDb)
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddDbContext<ConfigurationDbContext>(o =>
    o.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly)));
builder.Services.AddDbContext<PersistedGrantDbContext>(o =>
    o.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly)));
builder.Services.AddSingleton(new ConfigurationStoreOptions());
builder.Services.AddSingleton(new OperationalStoreOptions());

using var host = builder.Build();
using var scope = host.Services.CreateScope();
await scope.ServiceProvider.GetRequiredService<ConfigurationDbContext>().Database.MigrateAsync();
await scope.ServiceProvider.GetRequiredService<PersistedGrantDbContext>().Database.MigrateAsync();
// optionally seed clients/resources here
```

(Simpler: reuse IdentityServer's `AddConfigurationStore/AddOperationalStore` registrations.) Add retry around `MigrateAsync` if SQL Server accepts connections slowly.

## IdentityServer
Uses the same `identitydb` connection string, no startup migrations, and exposes `/health` so the API/web app `WaitFor` works:

```csharp
builder.Services.AddIdentityServer()
    .AddConfigurationStore(o => o.ConfigureDbContext = b => b.UseSqlServer(builder.Configuration.GetConnectionString("identitydb")))
    .AddOperationalStore(o => o.ConfigureDbContext = b => b.UseSqlServer(builder.Configuration.GetConnectionString("identitydb")));
builder.Services.AddHealthChecks();
app.MapHealthChecks("/health");
```
