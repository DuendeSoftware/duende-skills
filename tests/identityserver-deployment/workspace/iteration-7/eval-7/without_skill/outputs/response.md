# IdentityServer events → Seq

## Packages
```xml
<PackageReference Include="Serilog.AspNetCore" Version="9.*" />
<PackageReference Include="Serilog.Sinks.Seq" Version="9.*" />
```

## Program.cs
```csharp
using Duende.IdentityServer.Events;
using Duende.IdentityServer.Services;
using Serilog;
using Serilog.Core;

var builder = WebApplication.CreateBuilder(args);

builder.Host.UseSerilog((ctx, lc) => lc.ReadFrom.Configuration(ctx.Configuration));

// Dedicated audit logger for events
var seqUrl = builder.Configuration["Seq:ServerUrl"] ?? "http://seq:5341";
var auditLogger = new LoggerConfiguration()
    .Enrich.WithProperty("Application", "IdentityServer")
    .Enrich.WithProperty("LogType", "Audit")
    .WriteTo.Seq(seqUrl, apiKey: builder.Configuration["Seq:ApiKey"])
    .CreateLogger();
builder.Services.AddSingleton<Logger>(auditLogger);

builder.Services.AddIdentityServer(options =>
{
    options.Events.RaiseSuccessEvents = true;
    options.Events.RaiseFailureEvents = true;
    options.Events.RaiseErrorEvents = true;
    options.Events.RaiseInformationEvents = true;
})
.AddInMemoryIdentityResources(Config.IdentityResources)
.AddInMemoryApiScopes(Config.ApiScopes)
.AddInMemoryClients(Config.Clients);

// Replaces the default sink (DefaultEventSink, which writes to ILogger)
builder.Services.AddTransient<IEventSink, SeqEventSink>();

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();

public class SeqEventSink(Logger log) : IEventSink
{
    public Task PersistAsync(Event evt)
    {
        var level = evt.EventType switch
        {
            EventTypes.Failure => Serilog.Events.LogEventLevel.Warning,
            EventTypes.Error => Serilog.Events.LogEventLevel.Error,
            _ => Serilog.Events.LogEventLevel.Information
        };

        log.ForContext("EventId", evt.Id)
           .ForContext("EventCategory", evt.Category)
           .ForContext("EventType", evt.EventType.ToString())
           .ForContext("ActivityId", evt.ActivityId)
           .ForContext("RemoteIp", evt.RemoteIpAddress)
           .ForContext("Event", evt, destructureObjects: true)
           .Write(level, "{EventName} ({EventId}): {Message}", evt.Name, evt.Id, evt.Message);

        return Task.CompletedTask;
    }
}
```

Notes:
- `PersistAsync` runs inline on the request; Serilog's Seq sink is batched/async, so it won't block. If you write via HTTP yourself, queue to a background channel.
- Events contain subject IDs, client IDs and IPs (PII) — but not tokens. Secure Seq accordingly and set retention.
- Call `auditLogger.Dispose()`/`Log.CloseAndFlush()` on shutdown to flush buffered events.
- Event types: `TokenIssuedSuccessEvent`, `TokenIssuedFailureEvent`, `UserLoginSuccessEvent`, `UserLoginFailureEvent`, `ClientAuthenticationFailureEvent`, `ConsentGrantedEvent`, etc. You can raise your own via `IEventService.RaiseAsync`.
