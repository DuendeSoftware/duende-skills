Wire the graph with `WithReference` (connection info / service discovery) and `WaitFor` (startup ordering):

```csharp
var builder = DistributedApplication.CreateBuilder(args);

var sql = builder.AddSqlServer("sql")
    .WithLifetime(ContainerLifetime.Persistent);
var identityDb = sql.AddDatabase("identityserverdb");

var identityServer = builder.AddProject<Projects.IdentityServer>("identityserver")
    .WithReference(identityDb)
    .WaitFor(identityDb);

var weatherApi = builder.AddProject<Projects.WeatherApi>("weatherapi")
    .WithReference(identityServer)
    .WaitFor(identityServer)
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"));

builder.AddProject<Projects.WebApp>("webapp")
    .WithExternalHttpEndpoints()
    .WithReference(identityServer)
    .WithReference(weatherApi)
    .WaitFor(identityServer)
    .WaitFor(weatherApi)
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"));

builder.Build().Run();
```

Notes:
- `WaitFor(identityDb)` waits until the SQL container is healthy and the database exists.
- `WaitFor(identityServer)` waits until IdentityServer is running and, if it exposes health checks (`MapDefaultEndpoints()` / `/health`), healthy — so APIs don't fail fetching the discovery document. Add `.WithHttpHealthCheck("/health")` on IdentityServer for a stricter readiness signal.
- In IdentityServer, read the connection string with `builder.Configuration.GetConnectionString("identityserverdb")`.
