# Basic IdentityServer host with in-memory resources

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
    {
        options.Events.RaiseErrorEvents = true;
        options.Events.RaiseInformationEvents = true;
        options.Events.RaiseFailureEvents = true;
        options.Events.RaiseSuccessEvents = true;
    })
    .AddInMemoryIdentityResources(new IdentityResource[]
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    })
    .AddInMemoryApiScopes(new[]
    {
        new ApiScope("weatherapi", "Weather API")
    })
    .AddInMemoryClients(Array.Empty<Client>());

var app = builder.Build();

app.UseIdentityServer();

app.MapGet("/", () => "IdentityServer is running");

app.Run();
```

Notes:
- `UseIdentityServer()` adds the protocol endpoints (and authentication middleware).
- All four event flags enable error, information, failure and success events; register an `IEventSink` to send them somewhere other than the logger.
- Clients are an empty list for now. Add them later with `AddInMemoryClients`.
- For development, signing keys are managed automatically (automatic key management in licensed editions); for production, use persistent key storage.
