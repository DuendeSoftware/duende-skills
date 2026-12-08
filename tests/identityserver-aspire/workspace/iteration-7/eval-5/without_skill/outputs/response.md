IDX20803 means the API's JwtBearer handler couldn't fetch `{authority}/.well-known/openid-configuration`. In Aspire it's usually one of:

1. **Startup race** – the API starts before IdentityServer is listening. Fix with `WaitFor` (and a health check on IdentityServer).
2. **Wrong/missing authority** – hard-coded `https://localhost:5001` that doesn't match the port Aspire assigned. Pass the real endpoint from the AppHost.
3. **Dev certificate not trusted** – run `dotnet dev-certs https --trust`.
4. **Using a service-discovery URL (`https+http://identityserver`) as Authority** – the JwtBearer backchannel doesn't resolve it unless the backchannel uses service discovery, and the issuer would mismatch. Use the concrete endpoint URL.

AppHost:
```csharp
var builder = DistributedApplication.CreateBuilder(args);

var sql = builder.AddSqlServer("sql");
var identityDb = sql.AddDatabase("identityserverdb");

var identityServer = builder.AddProject<Projects.IdentityServer>("identityserver")
    .WithReference(identityDb)
    .WaitFor(identityDb)
    .WithHttpHealthCheck("/health");

var api = builder.AddProject<Projects.WeatherApi>("weatherapi")
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"))
    .WaitFor(identityServer);

builder.AddProject<Projects.WebApp>("webapp")
    .WithReference(api)
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"))
    .WaitFor(identityServer);

builder.Build().Run();
```

IdentityServer: call `builder.AddServiceDefaults()` and `app.MapDefaultEndpoints()` so `/health` exists.

API:
```csharp
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(o =>
    {
        o.Authority = builder.Configuration["Authentication:Authority"];
        o.Audience = "weatherapi";
        o.MapInboundClaims = false;
    });
```

Additional tips:
- Metadata is fetched lazily on the first request and retried (`RefreshInterval`), so a transient failure can also self-heal, but `WaitFor` removes the race.
- In containers, `RequireHttpsMetadata` and certificate trust matter; for dev only you can set `o.RequireHttpsMetadata = false` with an http authority.
- Check the dashboard logs for IdentityServer to confirm it actually started (e.g., DB migration errors).
