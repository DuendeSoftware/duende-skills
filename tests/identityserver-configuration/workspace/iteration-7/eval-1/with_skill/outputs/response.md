# Basic Duende IdentityServer host (in-memory, resources only)

## Program.cs

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    // Issuer is inferred from the request URL (don't set IssuerUri unless behind a proxy)

    // Enable all event types for diagnostics
    options.Events.RaiseErrorEvents = true;
    options.Events.RaiseInformationEvents = true;
    options.Events.RaiseFailureEvents = true;
    options.Events.RaiseSuccessEvents = true;
})
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients); // empty for now

var app = builder.Build();

app.UseIdentityServer(); // also adds UseAuthentication()
app.UseAuthorization();

app.MapGet("/", () => "IdentityServer is running");

app.Run();

public static class Config
{
    public static IEnumerable<IdentityResource> IdentityResources =>
        new IdentityResource[]
        {
            new IdentityResources.OpenId(),   // required: sub claim
            new IdentityResources.Profile()   // name, family_name, given_name, ...
        };

    public static IEnumerable<ApiScope> ApiScopes =>
        new ApiScope[]
        {
            new ApiScope("weatherapi", "Weather API")
        };

    public static IEnumerable<Client> Clients => Array.Empty<Client>();
}
```

## Notes

- `UseIdentityServer()` replaces `UseAuthentication()` – it registers both the IdentityServer middleware and authentication middleware.
- All four event flags (`RaiseErrorEvents`, `RaiseInformationEvents`, `RaiseFailureEvents`, `RaiseSuccessEvents`) are enabled; events are written via the default `IEventSink` (logging).
- Automatic key management is on by default, so no signing credential is required for development.
- `weatherapi` is a plain `ApiScope`; tokens won't contain an `aud` claim until you add an `ApiResource` (or set `EmitStaticAudienceClaim = true`).
- Registering an empty client list keeps the builder ready for clients later; in-memory stores are fine for dev — move to EF Core / Duende Storage for production.
