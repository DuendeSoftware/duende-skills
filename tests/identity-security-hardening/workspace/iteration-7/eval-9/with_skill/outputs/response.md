# Audit trail: IdentityServer events → Seq

## 1. Packages
```bash
dotnet add package Serilog.Sinks.Seq
```

## 2. Program.cs

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using Serilog;

var builder = WebApplication.CreateBuilder(args);

builder.Host.UseSerilog((ctx, lc) => lc
    .Enrich.FromLogContext()
    .WriteTo.Console()
    .WriteTo.Seq(
        serverUrl: ctx.Configuration["Seq:ServerUrl"] ?? "http://localhost:5341",
        apiKey: ctx.Configuration["Seq:ApiKey"])          // from secret store
    .ReadFrom.Configuration(ctx.Configuration));

builder.Services.AddIdentityServer(options =>
    {
        // Events are OFF by default: turn them on
        options.Events.RaiseSuccessEvents = true;
        options.Events.RaiseFailureEvents = true;
        options.Events.RaiseErrorEvents = true;
        options.Events.RaiseInformationEvents = true;
    })
    .AddDeveloperSigningCredential()
    // ... resources, scopes and clients unchanged ...
    ;

// Custom sink: REPLACES the default logger-based sink
builder.Services.AddTransient<IEventSink, SeqAuditEventSink>();

builder.Services.AddRazorPages();
// ... rest unchanged ...
```

## 3. Custom sink

```csharp
using Duende.IdentityServer.Events;
using Duende.IdentityServer.Services;
using Serilog.Context;

public sealed class SeqAuditEventSink : IEventSink
{
    private readonly ILogger<SeqAuditEventSink> _logger;

    public SeqAuditEventSink(ILogger<SeqAuditEventSink> logger) => _logger = logger;

    public Task PersistAsync(Event evt)
    {
        // Tag everything so Seq can filter: AuditTrail = true
        using (LogContext.PushProperty("AuditTrail", true))
        using (LogContext.PushProperty("EventCategory", evt.Category))
        using (LogContext.PushProperty("EventType", evt.EventType.ToString()))
        using (LogContext.PushProperty("EventId", evt.Id))
        using (LogContext.PushProperty("ActivityId", evt.ActivityId))
        using (LogContext.PushProperty("RemoteIp", evt.RemoteIpAddress))
        {
            var level = evt.EventType switch
            {
                EventTypes.Failure or EventTypes.Error => LogLevel.Warning,
                _ => LogLevel.Information
            };

            // @Event destructures the whole event (SubjectId, ClientId, Scopes, etc.)
            _logger.Log(level, "IdentityServer event {EventName} ({EventId}) {@Event}",
                evt.Name, evt.Id, evt);
        }
        return Task.CompletedTask;
    }
}
```
Because `IEventService` sends each event to **exactly one** `IEventSink`, registering this one **replaces** the default sink (which wrote events to the ASP.NET Core logger). The sink above logs through `ILogger`, so events still reach Console *and* Seq through Serilog. If you write a sink that posts straight to an HTTP API instead, you lose log output unless you also log yourself.

## 4. UI login events (you must raise these yourself)
IdentityServer raises protocol events (token issued, token failure, client auth failure, etc.) on its own. **Login success/failure happens in your UI code**, so you have to raise those events. In the login page (e.g. `Pages/Account/Login/Index.cshtml.cs`):

```csharp
public class Index : PageModel
{
    private readonly IEventService _events;
    private readonly IIdentityServerInteractionService _interaction;
    // + your user store

    public Index(IEventService events, IIdentityServerInteractionService interaction /*, ... */)
    {
        _events = events;
        _interaction = interaction;
    }

    public async Task<IActionResult> OnPost()
    {
        var context = await _interaction.GetAuthorizationContextAsync(Input.ReturnUrl);

        if (_users.ValidateCredentials(Input.Username, Input.Password))
        {
            var user = _users.FindByUsername(Input.Username);
            await _events.RaiseAsync(new UserLoginSuccessEvent(
                user.Username, user.SubjectId, user.Username,
                clientId: context?.Client.ClientId));
            // ... sign in, redirect ...
        }

        await _events.RaiseAsync(new UserLoginFailureEvent(
            Input.Username, "invalid credentials",
            clientId: context?.Client.ClientId));
        // ... show error ...
    }
}
```
Do the same for: logout (`UserLogoutSuccessEvent`), consent (`ConsentGrantedEvent` / `ConsentDeniedEvent`), external-provider logins, lockouts, and MFA failures. For custom ones, derive from `Event` with a **unique event id**.

## 5. appsettings.json
```json
{
  "Seq": { "ServerUrl": "https://seq.internal.example.com" },
  "Serilog": {
    "MinimumLevel": {
      "Default": "Information",
      "Override": { "Microsoft.AspNetCore": "Warning" }
    }
  }
}
```
(`Seq:ApiKey` comes from user-secrets, an environment variable or a vault.)

## Things you might miss
1. **Events are disabled by default.** Without the four `Raise*Events` flags, nothing goes to the sink.
2. **The custom sink replaces the default one.** Only one `IEventSink` is used; keep logging inside it if you want console/file output.
3. **UI logins aren't automatic.** Only events you raise in your login/logout/consent code appear.
4. **PII:** events include usernames, subject ids, client ids, scopes, redirect URIs and IP addresses (token values are obfuscated). Treat Seq as a sensitive system: access control, TLS, an API key with ingest-only permission, a retention policy and GDPR considerations. Don't log passwords in your own UI messages.
5. **Don't let log level filter out audit events:** a `MinimumLevel` override for `SeqAuditEventSink`'s namespace at Warning would drop success events. Better still, send audit events to a separate Seq API key/signal or a dedicated sink with `Filter.ByIncludingOnly(Matching.WithProperty("AuditTrail"))`.
6. **Behind a proxy**, set up ForwardedHeaders with trusted proxies, or `RemoteIpAddress` in every event will be the load balancer's IP.
7. **Durability:** Serilog.Sinks.Seq batches in memory; events can be lost if the process crashes or Seq is down. Use the durable buffer (`bufferBaseFilename`) or a queue if the audit trail has compliance weight. Don't do slow, blocking I/O in `PersistAsync`; it runs inline on the request.
8. **Tamper resistance:** an audit trail the app can delete isn't one. Restrict delete rights in Seq and/or forward to a write-once store or SIEM.
9. **Alerts:** set up Seq signals/alerts on spikes in `UserLoginFailureEvent`, `TokenIssuedFailureEvent`, `ClientAuthenticationFailureEvent`, `InvalidClientConfigurationEvent` (signs of brute force or a misconfigured client).
10. **Correlation:** `ActivityId` matches the request trace id, which lets you join events with request logs.
