# IdentityServer events to Seq

## Packages
```xml
<PackageReference Include="Serilog" Version="4.*" />
<PackageReference Include="Serilog.Sinks.Seq" Version="9.*" />
```

## Enable all event categories
```csharp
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

builder.Services.AddSingleton<IEventSink, SeqEventSink>();
```

## Custom IEventSink
```csharp
using Duende.IdentityServer.Events;
using Duende.IdentityServer.Services;
using Serilog;
using Serilog.Core;

public sealed class SeqEventSink : IEventSink, IDisposable
{
    private readonly Logger _seq;
    private readonly ILogger<SeqEventSink> _logger;

    public SeqEventSink(IConfiguration config, ILogger<SeqEventSink> logger)
    {
        _logger = logger;
        _seq = new LoggerConfiguration()
            .Enrich.WithProperty("Application", "IdentityServer")
            .WriteTo.Seq(config["Seq:ServerUrl"] ?? "http://localhost:5341",
                         apiKey: config["Seq:ApiKey"])
            .CreateLogger();
    }

    public Task PersistAsync(Event evt, CancellationToken ct = default)
    {
        try
        {
            if (evt.EventType is EventTypes.Success or EventTypes.Information)
                _seq.Information("{Name} ({Id}), Details: {@details}", evt.Name, evt.Id, evt);
            else
                _seq.Error("{Name} ({Id}), Details: {@details}", evt.Name, evt.Id, evt);

            // A custom sink REPLACES the default one: forward to ILogger too if you still want events in normal logs
            _logger.LogInformation("{Name} ({Id})", evt.Name, evt.Id);
        }
        catch (Exception ex)
        {
            // never let audit destination failures break the login/token flow
            _logger.LogError(ex, "Failed to write IdentityServer event {Name} to Seq", evt.Name);
        }
        return Task.CompletedTask;
    }

    public void Dispose() => _seq.Dispose();
}
```
(Match the `PersistAsync` signature to your IdentityServer version. v8 adds the `CancellationToken` parameter.)

The Serilog Seq sink batches and sends asynchronously, so `PersistAsync` doesn't block on network I/O. Register the sink as a **singleton** so you don't create a logger and HTTP client per event, and dispose it to flush on shutdown.

## Important notes
- **A custom `IEventSink` replaces the default sink.** `IEventService` sends each event to one sink. Your events stop going to the standard ASP.NET Core logger unless your sink forwards them, which is why the example also writes to `ILogger`. To send to several destinations, write a fan-out sink.
- **Plan for destination failures.** If Seq is down, decide whether audit events can be dropped. If not, use a durable buffer (Serilog's `bufferBaseFilename` / durable mode, or a queue).
- **Protect the audit store.** Restrict who can write to and delete from Seq, and use API keys with ingest-only permission for the app.
- Events contain IDs, client IDs, subject IDs and IPs, not tokens. They're a much safer audit source than Debug logs.

## Raising your own events (for example in the login page)
```csharp
await _events.RaiseAsync(new UserLoginSuccessEvent(user.Username, user.SubjectId, user.Username, clientId: context?.Client.ClientId));
await _events.RaiseAsync(new UserLoginFailureEvent(model.Username, "invalid credentials", clientId: context?.Client.ClientId));
```
