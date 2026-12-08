# OpenTelemetry for IdentityServer (Prometheus + tracing)

## Packages
```xml
<PackageReference Include="OpenTelemetry.Extensions.Hosting" Version="1.*" />
<PackageReference Include="OpenTelemetry.Instrumentation.AspNetCore" Version="1.*" />
<PackageReference Include="OpenTelemetry.Instrumentation.Http" Version="1.*" />
<PackageReference Include="OpenTelemetry.Instrumentation.SqlClient" Version="1.*-*" />
<PackageReference Include="OpenTelemetry.Exporter.OpenTelemetryProtocol" Version="1.*" />
<PackageReference Include="OpenTelemetry.Exporter.Prometheus.AspNetCore" Version="1.*-*" />
```

## Program.cs
```csharp
using Duende.IdentityServer;
using OpenTelemetry.Metrics;
using OpenTelemetry.Resources;
using OpenTelemetry.Trace;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

builder.Services.AddOpenTelemetry()
    .ConfigureResource(r => r.AddService("identityserver",
        serviceVersion: typeof(Program).Assembly.GetName().Version?.ToString()))
    .WithMetrics(m => m
        .AddMeter(Telemetry.ServiceName)          // "Duende.IdentityServer" meter
        .AddAspNetCoreInstrumentation()
        .AddHttpClientInstrumentation()
        .AddRuntimeInstrumentation()
        .AddPrometheusExporter())
    .WithTracing(t => t
        // Production-appropriate IdentityServer sources only:
        .AddSource(IdentityServerConstants.Tracing.Basic)
        .AddSource(IdentityServerConstants.Tracing.Stores)
        // Deliberately NOT adding Tracing.Cache, Tracing.Services, Tracing.Validation
        // — those are very chatty and intended for diagnostics.
        .AddAspNetCoreInstrumentation(o =>
            o.Filter = ctx => !ctx.Request.Path.StartsWithSegments("/metrics")
                           && !ctx.Request.Path.StartsWithSegments("/health"))
        .AddHttpClientInstrumentation()
        .AddSqlClientInstrumentation()
        .SetSampler(new ParentBasedSampler(new TraceIdRatioBasedSampler(0.1)))
        .AddOtlpExporter()); // OTEL_EXPORTER_OTLP_ENDPOINT -> Jaeger/Tempo/collector

var app = builder.Build();

app.UseIdentityServer();

app.MapPrometheusScrapingEndpoint("/metrics"); // consider restricting to internal network
app.MapGet("/", () => "IdentityServer is running");

app.Run();
```

(`Telemetry.ServiceName` is `Duende.IdentityServer.Telemetry.ServiceName`; you can also just use the string `"Duende.IdentityServer"`. Add `OpenTelemetry.Instrumentation.Runtime` for runtime metrics.)

Notes:
- IdentityServer emits metrics like successful/failed token issuance, client authentication failures, and active requests — useful for alerts.
- Protect `/metrics` (internal port or network policy); don't expose it publicly.
- Avoid adding exception/attribute enrichment that might capture tokens or secrets.
