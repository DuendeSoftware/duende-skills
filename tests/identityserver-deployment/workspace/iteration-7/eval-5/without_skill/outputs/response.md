# Production logging for IdentityServer

`Debug` makes IdentityServer log raw request parameters, token request details and validation output — which can include tokens/secrets (and PII). In production use `Warning` by default and `Information` for IdentityServer at most.

## appsettings.Production.json (or update appsettings.json)
```json
{
  "Logging": {
    "LogLevel": {
      "Default": "Warning",
      "Microsoft": "Warning",
      "Microsoft.AspNetCore": "Warning",
      "Microsoft.Hosting.Lifetime": "Information",
      "Microsoft.EntityFrameworkCore": "Warning",
      "Microsoft.EntityFrameworkCore.Database.Command": "Warning",
      "Duende": "Warning",
      "Duende.IdentityServer": "Information"
    }
  },
  "AllowedHosts": "login.example.com",
  "ConnectionStrings": {
    "DefaultConnection": "..."
  }
}
```
Keep `Debug`/`Trace` only in `appsettings.Development.json`. Don't enable `EnableSensitiveDataLogging` in EF Core in production.

Optionally also make IdentityServer avoid logging sensitive values:
```csharp
builder.Services.AddIdentityServer(options =>
{
    options.Logging.TokenRequestSensitiveValuesFilter = new HashSet<string>
    {
        "client_secret", "password", "client_assertion", "refresh_token", "device_code", "code", "code_verifier"
    };
    options.Logging.AuthorizeRequestSensitiveValuesFilter = new HashSet<string> { "id_token_hint" };
})
```

## Filtering OperationCanceledException noise
When a client disconnects, `HttpContext.RequestAborted` cancels and IdentityServer/EF throw `OperationCanceledException`, logged as errors. IdentityServer has a built-in filter option:

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.Logging.UnhandledExceptionLoggingFilter = (context, exception) =>
    {
        if (context.RequestAborted.IsCancellationRequested &&
            exception is OperationCanceledException)
        {
            return false; // don't log
        }
        return true;
    };
})
.AddInMemoryIdentityResources(Config.IdentityResources)
.AddInMemoryApiScopes(Config.ApiScopes)
.AddInMemoryClients(Config.Clients);
```

(This is the default behaviour in recent versions; set it explicitly if you want to customise it.)

If you use Serilog, add an equivalent filter:
```csharp
.Filter.ByExcluding(e => e.Exception is OperationCanceledException)
```
and set `MinimumLevel.Override("Duende", LogEventLevel.Information)` etc.
