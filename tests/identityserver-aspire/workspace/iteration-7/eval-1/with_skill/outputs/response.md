# Full dependency graph in the AppHost

```csharp
var builder = DistributedApplication.CreateBuilder(args);

// SQL Server + dedicated IdentityServer database
var sqlServer = builder.AddSqlServer("sql");
var identityDb = sqlServer.AddDatabase("identitydb");

// IdentityServer waits for the database
var identityServer = builder.AddProject<Projects.IdentityServer>("identity-server")
    .WithReference(identityDb)          // sets ConnectionStrings__identitydb
    .WaitFor(sqlServer);

// Weather API waits for IdentityServer (needs JWKS for token validation)
var api = builder.AddProject<Projects.WeatherApi>("weather-api")
    .WithReference(identityServer)
    .WaitFor(identityServer)
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"));

// Web app waits for IdentityServer (needs discovery doc for OIDC) and calls the API
var webApp = builder.AddProject<Projects.WebApp>("web-app")
    .WithReference(identityServer)
    .WaitFor(identityServer)
    .WithReference(api)
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"));

builder.Build().Run();
```

Dependency flow:

```
sql ─► identity-server ─► weather-api
                       ─► web-app ──► weather-api
```

## Why both `WithReference` and `WaitFor`

| Call | Effect |
|---|---|
| `WithReference(identityServer)` | Exposes IdentityServer's endpoint URL to the dependent service |
| `WaitFor(identityServer)` | Holds the dependent until IdentityServer's health check reports healthy |

`WithReference` alone doesn't stop the API/web app starting too early; without `WaitFor` you get `IDX20803: Unable to obtain configuration from '.../.well-known/openid-configuration'`.

## Make IdentityServer report health

`WaitFor` relies on a health endpoint, so in IdentityServer's `Program.cs`:

```csharp
builder.Services.AddHealthChecks();
// optionally: .AddDbContextCheck<ConfigurationDbContext>(tags: ["ready"]);
app.MapHealthChecks("/health");
```

(If you use `AddServiceDefaults()` / `MapDefaultEndpoints()`, `/health` and `/alive` are already mapped.)

And point the EF stores at the `identitydb` connection string:

```csharp
builder.Services.AddIdentityServer()
    .AddConfigurationStore(o => o.ConfigureDbContext = b =>
        b.UseSqlServer(builder.Configuration.GetConnectionString("identitydb")))
    .AddOperationalStore(o => o.ConfigureDbContext = b =>
        b.UseSqlServer(builder.Configuration.GetConnectionString("identitydb")));
```
