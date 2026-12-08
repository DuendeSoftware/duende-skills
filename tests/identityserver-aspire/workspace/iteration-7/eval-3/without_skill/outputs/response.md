IdentityServer emits traces/metrics via `ActivitySource`/`Meter` names, so you only need the string names — no Duende package reference in ServiceDefaults.

In `ServiceDefaults/Extensions.cs`, `ConfigureOpenTelemetry`:

```csharp
builder.Services.AddOpenTelemetry()
    .WithMetrics(metrics =>
    {
        metrics.AddAspNetCoreInstrumentation()
               .AddHttpClientInstrumentation()
               .AddRuntimeInstrumentation()
               .AddMeter("Duende.IdentityServer");
    })
    .WithTracing(tracing =>
    {
        tracing.AddSource(builder.Environment.ApplicationName)
               .AddSource("Duende.IdentityServer")
               .AddSource("Duende.IdentityServer.Cache")
               .AddSource("Duende.IdentityServer.Services")
               .AddSource("Duende.IdentityServer.Stores")
               .AddSource("Duende.IdentityServer.Validation")
               .AddAspNetCoreInstrumentation()
               .AddHttpClientInstrumentation();
    });
```

- Tracing sources: `Duende.IdentityServer` (main), plus `.Cache`, `.Services`, `.Stores`, `.Validation` for more detail. (IdentityServer exposes these as constants in `IdentityServerConstants.Tracing`, but using literal strings avoids the package dependency.) You can also use a wildcard: `AddSource("Duende.IdentityServer*")`.
- Meter: `Duende.IdentityServer` (token issuance, failures, active requests, etc.).
- Optionally add `AddSqlClientInstrumentation()`/EF Core instrumentation for store queries. Data is exported to the Aspire dashboard via OTLP (`UseOtlpExporter()`).
