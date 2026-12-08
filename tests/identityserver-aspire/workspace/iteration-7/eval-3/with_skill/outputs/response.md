# IdentityServer telemetry in Aspire service defaults

In the ServiceDefaults project's `Extensions.cs`, `ConfigureOpenTelemetry`, add the sources as **string literals** — don't use `IdentityServerConstants.Tracing.*` / `Telemetry.ServiceName`, so the shared project needs no Duende package reference.

```csharp
public static TBuilder ConfigureOpenTelemetry<TBuilder>(this TBuilder builder)
    where TBuilder : IHostApplicationBuilder
{
    builder.Logging.AddOpenTelemetry(logging =>
    {
        logging.IncludeFormattedMessage = true;
        logging.IncludeScopes = true;
    });

    builder.Services.AddOpenTelemetry()
        .WithMetrics(metrics =>
        {
            metrics
                .AddMeter("Duende.IdentityServer")
                .AddAspNetCoreInstrumentation()
                .AddHttpClientInstrumentation()
                .AddRuntimeInstrumentation();
        })
        .WithTracing(tracing =>
        {
            tracing
                .AddSource(builder.Environment.ApplicationName)
                // Duende IdentityServer trace sources
                .AddSource("Duende.IdentityServer")
                .AddSource("Duende.IdentityServer.Cache")
                .AddSource("Duende.IdentityServer.Services")
                .AddSource("Duende.IdentityServer.Stores")
                .AddSource("Duende.IdentityServer.Validation")
                .AddAspNetCoreInstrumentation()
                .AddHttpClientInstrumentation();
        });

    builder.AddOpenTelemetryExporters();
    return builder;
}
```

Summary:

| Signal | Name(s) |
|---|---|
| Tracing | `Duende.IdentityServer`, `Duende.IdentityServer.Cache`, `Duende.IdentityServer.Services`, `Duende.IdentityServer.Stores`, `Duende.IdentityServer.Validation` |
| Metrics | `Duende.IdentityServer` |

Registering sources that no service emits is harmless, so the APIs/web app can share the same defaults. Only the IdentityServer project references `Duende.IdentityServer`. The data shows up in the Aspire dashboard via the OTLP exporter.
