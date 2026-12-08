# Production logging for IdentityServer

## The problem
`"Default": "Debug"` (and anything at `Trace`) makes IdentityServer log **sensitive data such as tokens**, and it produces a huge volume of log output. `Trace` and `Debug` must **never** be enabled in production.

## appsettings.json / appsettings.Production.json
```json
{
  "Logging": {
    "LogLevel": {
      "Default": "Warning",
      "Microsoft.AspNetCore": "Warning",
      "Microsoft.EntityFrameworkCore": "Warning",
      "Duende.IdentityServer": "Warning"
    }
  },
  "AllowedHosts": "*",
  "ConnectionStrings": {
    "DefaultConnection": "Server=localhost;Database=IdentityServer;Trusted_Connection=True;MultipleActiveResultSets=true"
  }
}
```

- Put production values in `appsettings.Production.json`, and keep `Debug` only in `appsettings.Development.json`.
- Raise `Duende.IdentityServer` to `Information` **only temporarily** while troubleshooting, using an environment variable such as `Logging__LogLevel__Duende.IdentityServer=Information`. Never go to `Debug` or `Trace`.
- Remove any tokens that are already in your log store, and treat them as compromised. Revoke refresh tokens and rotate anything exposed. Then restrict who can read the logs.

## Filtering OperationCanceledException noise
When a client disconnects, the request is aborted and an `OperationCanceledException` is thrown. Configure IdentityServer's unhandled-exception logging filter:

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.Logging.UnhandledExceptionLoggingFilter = (context, exception) =>
    {
        // Return false to suppress, true to log
        if (context.RequestAborted.IsCancellationRequested &&
            exception is OperationCanceledException)
        {
            return false; // client went away: not an error
        }
        return true;
    };
})
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);
```

Suppressing cancelled-request exceptions is already the default. Set the filter explicitly if you've changed it, or if you want to extend it, for example to also suppress `TaskCanceledException` (a subclass, so it's covered) or other known-noisy exceptions. Only suppress when `RequestAborted` is cancelled, so that genuine timeouts are still logged.

## Better than verbose logs for auditing
Use the **events system** (`options.Events.RaiseFailureEvents = true`, and so on) plus OpenTelemetry metrics and traces. Together they give structured audit and monitoring data without logging token values.
