# OpenTelemetry for IdentityServer (Prometheus metrics + production tracing)

## Packages
```bash
dotnet add package OpenTelemetry
dotnet add package OpenTelemetry.Extensions.Hosting
dotnet add package OpenTelemetry.Instrumentation.AspNetCore
dotnet add package OpenTelemetry.Exporter.OpenTelemetryProtocol
dotnet add package OpenTelemetry.Exporter.Prometheus.AspNetCore --prerelease
```

## Program.cs
```csharp
using Duende.IdentityServer;
using Microsoft.EntityFrameworkCore;
using OpenTelemetry.Resources;
using OpenTelemetry.Metrics;
using OpenTelemetry.Trace;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

// Correlate ILogger logs with traces
builder.Logging.AddOpenTelemetry(o =>
{
    o.IncludeFormattedMessage = true;
    o.IncludeScopes = true;
});

var otel = builder.Services.AddOpenTelemetry();

otel.ConfigureResource(r => r.AddService(builder.Environment.ApplicationName));

otel.WithMetrics(m => m
    .AddMeter("Duende.IdentityServer")      // IdentityServer's meter (Telemetry.ServiceName)
    .AddAspNetCoreInstrumentation()
    .AddPrometheusExporter());

otel.WithTracing(t => t
    // Production: Basic only (high-level protocol activity)
    .AddSource(IdentityServerConstants.Tracing.Basic)
    // Verbose: enable only temporarily when troubleshooting
    // .AddSource(IdentityServerConstants.Tracing.Cache)
    // .AddSource(IdentityServerConstants.Tracing.Services)
    // .AddSource(IdentityServerConstants.Tracing.Stores)
    // .AddSource(IdentityServerConstants.Tracing.Validation)
    .AddAspNetCoreInstrumentation()
    .AddOtlpExporter());   // send to Jaeger/Tempo/collector via OTEL_EXPORTER_OTLP_ENDPOINT

var app = builder.Build();

app.UseIdentityServer();

// Prometheus scrape endpoint: /metrics
app.UseOpenTelemetryPrometheusScrapingEndpoint();

app.MapGet("/", () => "IdentityServer is running");
app.Run();
// ... Config unchanged
```

## Why only `Basic`
`Cache`, `Services`, `Stores` and `Validation` produce a span for almost every internal operation. That generates a large volume of trace data and adds cost in production. Start with `Basic` and add the others only while you're investigating a specific problem. A config switch makes that easy:

```csharp
if (builder.Configuration.GetValue<bool>("Telemetry:VerboseTracing"))
    t.AddSource(IdentityServerConstants.Tracing.Stores, IdentityServerConstants.Tracing.Validation, ...);
```

## Metrics you get
The meter is `Duende.IdentityServer`. Useful counters for dashboards and alerts:
- `tokenservice.operation`
- `tokenservice.token_issued`
- `tokenservice.client.secret_validation` (failures can indicate attacks or misconfiguration)
- `active_requests`
- From the UI: `tokenservice.user_login`, `user_logout`, `tokenservice.consent`

Full list: https://docs.duendesoftware.com/identityserver/diagnostics/otel/

## Prometheus scrape config
```yaml
scrape_configs:
  - job_name: identityserver
    metrics_path: /metrics
    static_configs:
      - targets: ['identityserver:8080']
```
Don't expose `/metrics` publicly. Restrict it to the internal network, a separate port, or a network policy.
