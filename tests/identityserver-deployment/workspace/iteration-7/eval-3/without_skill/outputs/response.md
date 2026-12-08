# Health checks for IdentityServer (EF Core stores)

Separate **liveness** (process alive, no dependencies) from **readiness** (DB reachable, can serve traffic). Don't put DB checks in liveness, or a DB blip restarts all pods.

## Packages
```xml
<PackageReference Include="Microsoft.Extensions.Diagnostics.HealthChecks.EntityFrameworkCore" Version="10.0.0" />
```

## Program.cs
```csharp
using Duende.IdentityServer.EntityFramework.DbContexts;
using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Diagnostics.HealthChecks;

var builder = WebApplication.CreateBuilder(args);
var cs = builder.Configuration.GetConnectionString("DefaultConnection");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    .AddConfigurationStore(o => o.ConfigureDbContext = b =>
        b.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly)))
    .AddOperationalStore(o =>
    {
        o.ConfigureDbContext = b => b.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly));
        o.EnableTokenCleanup = true;
    });

builder.Services.AddHealthChecks()
    .AddCheck("self", () => HealthCheckResult.Healthy(), tags: ["live"])
    .AddDbContextCheck<ConfigurationDbContext>("configuration-store", tags: ["ready"],
        customTestQuery: (db, ct) => db.Clients.AnyAsync(ct).ContinueWith(_ => true, ct))
    .AddDbContextCheck<PersistedGrantDbContext>("operational-store", tags: ["ready"])
    .AddCheck<DiscoveryHealthCheck>("discovery", tags: ["ready"]);

builder.Services.AddHttpClient();

var app = builder.Build();

app.UseIdentityServer();

app.MapHealthChecks("/health/live", new HealthCheckOptions { Predicate = r => r.Tags.Contains("live") });
app.MapHealthChecks("/health/ready", new HealthCheckOptions { Predicate = r => r.Tags.Contains("ready") });

app.MapGet("/", () => "IdentityServer is running");
app.Run();

// Optional: verify IdentityServer can produce discovery + signing keys
public class DiscoveryHealthCheck(Duende.IdentityServer.Services.IKeyMaterialService keys) : IHealthCheck
{
    public async Task<HealthCheckResult> CheckHealthAsync(HealthCheckContext context, CancellationToken ct = default)
    {
        try
        {
            var creds = await keys.GetAllSigningCredentialsAsync();
            return creds.Any() ? HealthCheckResult.Healthy() : HealthCheckResult.Unhealthy("No signing keys");
        }
        catch (Exception ex) { return HealthCheckResult.Unhealthy("Key material unavailable", ex); }
    }
}
```

Keep health endpoints out of public exposure if desired (`.RequireHost("*:8081")` on a management port) and avoid returning detailed exception info.

## Kubernetes probes
```yaml
livenessProbe:
  httpGet: { path: /health/live, port: 8080 }
  periodSeconds: 10
  failureThreshold: 3
readinessProbe:
  httpGet: { path: /health/ready, port: 8080 }
  periodSeconds: 10
  failureThreshold: 3
startupProbe:
  httpGet: { path: /health/live, port: 8080 }
  failureThreshold: 30
  periodSeconds: 2
```

## Dockerfile
```dockerfile
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY . .
RUN dotnet publish -c Release -o /app

FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY --from=build /app .
# aspnet image has no curl; install it (or use a tiny health probe binary)
USER root
RUN apt-get update && apt-get install -y --no-install-recommends curl && rm -rf /var/lib/apt/lists/*
USER app
ENV ASPNETCORE_HTTP_PORTS=8080
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD curl -fsS http://localhost:8080/health/live || exit 1
ENTRYPOINT ["dotnet", "IdentityServer.dll"]
```

Note: Kubernetes ignores Docker `HEALTHCHECK`; it's for Docker/Compose. Kubernetes uses the probes above.
