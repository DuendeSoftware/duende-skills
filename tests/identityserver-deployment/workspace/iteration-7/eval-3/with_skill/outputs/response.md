# Health checks for IdentityServer (liveness + readiness)

The recommended approach is:
- a **liveness** endpoint that runs **no** dependency checks. It only proves the pipeline responds, so a database outage doesn't make Kubernetes kill healthy pods.
- a **readiness** endpoint that runs tagged dependency checks: the configuration store and the operational store.

Don't write custom `IHealthCheck` classes that call the discovery or JWKS endpoint handlers. The docs no longer recommend that.

## Package
```xml
<PackageReference Include="Microsoft.Extensions.Diagnostics.HealthChecks.EntityFrameworkCore" Version="10.0.0" />
```

## Program.cs
```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.EntityFramework.DbContexts;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);
var cs = builder.Configuration.GetConnectionString("DefaultConnection");
var migrationsAssembly = typeof(Program).Assembly.FullName;

builder.Services.AddIdentityServer()
    .AddConfigurationStore(options =>
        options.ConfigureDbContext = b => b.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly)))
    .AddConfigurationStoreCache()
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly));
        options.EnableTokenCleanup = true;
    });

builder.Services.AddHealthChecks()
    .AddDbContextCheck<ConfigurationDbContext>("configuration-store", tags: ["db", "ready"])
    .AddDbContextCheck<PersistedGrantDbContext>("operational-store", tags: ["db", "ready"]);

var app = builder.Build();

app.UseIdentityServer();

// Liveness: runs no checks, only proves the process/pipeline responds
app.MapHealthChecks("/health/live", new() { Predicate = _ => false });

// Readiness: runs checks tagged "ready" (both EF stores)
app.MapHealthChecks("/health/ready", new() { Predicate = check => check.Tags.Contains("ready") });

app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

`AddDbContextCheck` calls `CanConnectAsync` on each context. You can extend readiness with more tags, for example a check that `GetPendingMigrationsAsync()` is empty, so a pod running against an un-migrated schema isn't marked ready. Tags also let you build separate endpoints per store (config, signing key store, operational).

## Kubernetes probes
```yaml
livenessProbe:
  httpGet: { path: /health/live, port: 8080 }
  initialDelaySeconds: 10
  periodSeconds: 10
readinessProbe:
  httpGet: { path: /health/ready, port: 8080 }
  initialDelaySeconds: 5
  periodSeconds: 10
  failureThreshold: 3
```

## Dockerfile
```dockerfile
FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY ./publish .
# the default chiseled/aspnet images may not include curl; install it or use a small probe tool
RUN apt-get update && apt-get install -y --no-install-recommends curl && rm -rf /var/lib/apt/lists/*
ENV ASPNETCORE_URLS=http://+:5000
EXPOSE 5000
HEALTHCHECK --interval=30s --timeout=5s --retries=3 \
  CMD curl --fail http://localhost:5000/health/live || exit 1
ENTRYPOINT ["dotnet", "IdentityServer.dll"]
```

Kubernetes ignores the Docker `HEALTHCHECK` and uses its own probes. The `HEALTHCHECK` is still useful for Docker or Compose.
