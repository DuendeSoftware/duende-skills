# Audit trail: IdentityServer events to Seq

## 1. Packages

```bash
dotnet add package Serilog.Sinks.Seq
```

## 2. Enable the events and register the sink

IdentityServer raises no events by default. Turn on all four categories:

```csharp
builder.Host.UseSerilog((ctx, lc) => lc
    .Enrich.FromLogContext()
    .Enrich.WithProperty("Application", "IdentityServer")
    .WriteTo.Console()
    .WriteTo.Seq(
        ctx.Configuration["Seq:ServerUrl"] ?? "http://seq:5341",
        apiKey: ctx.Configuration["Seq:ApiKey"])
    .ReadFrom.Configuration(ctx.Configuration));

builder.Services.AddIdentityServer(options =>
    {
        options.Events.RaiseErrorEvents = true;
        options.Events.RaiseFailureEvents = true;
        options.Events.RaiseInformationEvents = true;
        options.Events.RaiseSuccessEvents = true;
    })
    // ... signing, resources, clients
    ;

// Replace the default sink (which just logs) with our structured audit sink
builder.Services.AddTransient<IEventSink, SeqAuditEventSink>();
```

## 3. Custom sink

```csharp
using Duende.IdentityServer.Events;
using Duende.IdentityServer.Services;
using Serilog;
using Serilog.Context;

public sealed class SeqAuditEventSink : IEventSink
{
    private static readonly Serilog.ILogger Audit =
        Log.ForContext("LogType", "Audit").ForContext<SeqAuditEventSink>();

    public Task PersistAsync(Event evt)
    {
        var level = evt.EventType switch
        {
            EventTypes.Error   => Serilog.Events.LogEventLevel.Error,
            EventTypes.Failure => Serilog.Events.LogEventLevel.Warning,
            _                  => Serilog.Events.LogEventLevel.Information
        };

        using (LogContext.PushProperty("EventId", evt.Id))
        using (LogContext.PushProperty("EventCategory", evt.Category))
        using (LogContext.PushProperty("EventType", evt.EventType.ToString()))
        using (LogContext.PushProperty("ActivityId", evt.ActivityId))
        using (LogContext.PushProperty("RemoteIp", evt.RemoteIpAddress))
        using (LogContext.PushProperty("ProcessId", evt.ProcessId))
        {
            // Destructure the whole event (@) so subject, client id, scopes, etc. are queryable in Seq
            Audit.Write(level, "IdentityServer {EventName}: {Message} {@Event}",
                evt.Name, evt.Message, evt);
        }

        return Task.CompletedTask;
    }
}
```

`PersistAsync` must be fast and must not throw. IdentityServer calls it inline. Serilog's Seq sink is already batched and asynchronous, so this is fine.

## 4. Capture UI logins (successful and failed)

IdentityServer **does not** raise login events by itself. Your login page must do it. In the QuickStart UI `Pages/Account/Login/Index.cshtml.cs`, inject `IEventService`:

```csharp
if (result.Succeeded)
{
    var user = await _userManager.FindByNameAsync(Input.Username);
    await _events.RaiseAsync(new UserLoginSuccessEvent(
        user!.UserName, user.Id, user.UserName,
        clientId: context?.Client.ClientId));
    // ...
}
else
{
    var reason = result.IsLockedOut ? "locked out"
               : result.IsNotAllowed ? "not allowed"
               : "invalid credentials";
    await _events.RaiseAsync(new UserLoginFailureEvent(
        Input.Username, reason, clientId: context?.Client.ClientId));
    ModelState.AddModelError(string.Empty, "Invalid username or password"); // generic message to the user
}
```

Also raise the matching events for:
- external (Google, etc.) logins in the external callback: `UserLoginSuccessEvent` with the provider name;
- logout: `UserLogoutSuccessEvent`;
- consent: `ConsentGrantedEvent` and `ConsentDeniedEvent`;
- cancelled logins: `UserLoginFailureEvent` with the reason "user canceled".

## 5. Configuration

```json
"Seq": {
  "ServerUrl": "https://seq.internal.example.com",
  "ApiKey": ""
}
```

Supply the API key through an environment variable or secret store, not appsettings.

## Things you might miss

- **The events flags.** Without `options.Events.Raise*Events = true`, nothing is emitted, even with a sink registered.
- **Login events are your job.** Custom login pages that don't call `IEventService.RaiseAsync` produce no login audit records. Check every path: local, external, MFA, lockout and cancel.
- **Real client IPs.** Behind a load balancer, `RemoteIpAddress` is the proxy's IP unless `UseForwardedHeaders` is configured with trusted proxies.
- **PII and secrets.** Events contain the subject ID, username, client ID and scopes. Don't log passwords, tokens or full request bodies. Usernames on failed logins can be mistyped passwords, so consider masking or hashing them. Document retention for GDPR.
- **Account enumeration.** Show the user a generic error, and record the detailed reason only in the audit log.
- **Tamper resistance and retention.** Restrict who can delete or modify in Seq (API key with ingest-only permissions). Set retention policies, and forward to a SIEM or immutable store if compliance requires it.
- **Resilience.** If Seq is down, the Serilog sink buffers in memory and can lose events. Use `bufferBaseFilename` (durable mode) or an intermediate collector (OpenTelemetry Collector, Fluent Bit) for guaranteed delivery.
- **Avoid duplicates.** The default sink also writes events through `ILogger`. When you register your own `IEventSink`, it replaces the default, which is what we want.
- **Correlation.** `ActivityId` links events to request logs. Keep `Enrich.FromLogContext()` and consider OpenTelemetry tracing.
- **Alerting.** Create Seq signals and alerts, for example on spikes in `UserLoginFailure`, `TokenIssuedFailure` or `InvalidClientConfiguration`, which can mean credential stuffing or misconfiguration.
- **Log levels.** Don't let `"Duende": "Warning"` filtering in config suppress the audit logger. Keep the `LogType=Audit` source at Information or above.
