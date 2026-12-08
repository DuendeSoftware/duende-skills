# Fixing IDX20803 in Aspire

## Cause
The API's JWT Bearer handler fetches `/.well-known/openid-configuration` and JWKS from IdentityServer. Aspire starts projects in parallel, so the API comes up before IdentityServer is ready (or doesn't know its URL) and the metadata download fails.

## Fix: model the dependency + pass the authority + expose health

### AppHost `Program.cs`

```csharp
var builder = DistributedApplication.CreateBuilder(args);

var sqlServer = builder.AddSqlServer("sql");
var identityDb = sqlServer.AddDatabase("identitydb");

var identityServer = builder.AddProject<Projects.IdentityServer>("identity-server")
    .WithReference(identityDb)
    .WaitFor(sqlServer);

var api = builder.AddProject<Projects.WeatherApi>("weather-api")
    .WithReference(identityServer)
    .WaitFor(identityServer)   // <- key fix
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"));

var webApp = builder.AddProject<Projects.WebApp>("web-app")
    .WithReference(identityServer)
    .WaitFor(identityServer)
    .WithReference(api)
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"));

builder.Build().Run();
```

`WithReference` provides the URL; `WaitFor` holds the API until IdentityServer is healthy. You need both.

### IdentityServer: health checks
`WaitFor` needs a readiness signal:

```csharp
builder.Services.AddHealthChecks()
    .AddDbContextCheck<ConfigurationDbContext>(tags: ["ready"]); // optional readiness
app.MapHealthChecks("/health");
```
(or `AddServiceDefaults()` + `app.MapDefaultEndpoints()`).

### API: read the authority from config

```csharp
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(o =>
    {
        o.Authority = builder.Configuration["Authentication:Authority"];
        o.Audience = "weather-api";
    });
```

## Other things to check
- Authority uses the **https** endpoint and the dev cert is trusted (`dotnet dev-certs https --trust`).
- Don't set `IssuerUri` unless the internal URL differs from what clients use — a mismatch gives issuer validation errors.
- IdentityServer itself started OK (check its logs in the dashboard; e.g. DB/migrations failed → it never gets healthy).
