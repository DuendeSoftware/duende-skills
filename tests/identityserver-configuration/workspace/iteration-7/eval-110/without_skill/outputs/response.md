# Custom `IResourceValidator` wrapping the default

The interface has one method:

```csharp
Task<ResourceValidationResult> ValidateRequestedResourcesAsync(ResourceValidationRequest request);
```

`ResourceValidationRequest` contains `Client`, `Scopes` (raw requested scope strings) and `ResourceIndicators`.

## Decorator
```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Validation;
using Microsoft.Extensions.Logging;

public class CustomResourceValidator : IResourceValidator
{
    private readonly DefaultResourceValidator _inner;
    private readonly ILogger<CustomResourceValidator> _logger;

    public CustomResourceValidator(DefaultResourceValidator inner, ILogger<CustomResourceValidator> logger)
    {
        _inner = inner;
        _logger = logger;
    }

    public async Task<ResourceValidationResult> ValidateRequestedResourcesAsync(ResourceValidationRequest request)
    {
        // pre-validation
        if (request.Scopes.Contains("admin") && !request.Client.ClientId.StartsWith("internal-"))
        {
            _logger.LogWarning("Client {ClientId} requested admin scope", request.Client.ClientId);
            var denied = new ResourceValidationResult();
            denied.InvalidScopes.Add("admin");
            return denied;
        }

        var result = await _inner.ValidateRequestedResourcesAsync(request);

        // post-validation: inspect/modify result
        if (result.Succeeded)
        {
            _logger.LogDebug("Validated scopes {Scopes} for {ClientId}",
                string.Join(' ', result.RawScopeValues), request.Client.ClientId);
        }

        return result;
    }
}
```

## Registration
```csharp
using Duende.IdentityServer.Validation;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

// register the default as a concrete type so it can be injected
builder.Services.AddTransient<DefaultResourceValidator>();
// replace the IResourceValidator registration (registered after AddIdentityServer so it wins)
builder.Services.AddTransient<IResourceValidator, CustomResourceValidator>();

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

Notes:
- Register after `AddIdentityServer()`. IdentityServer uses `TryAdd`, but the last `IResourceValidator` registration wins either way.
- `DefaultResourceValidator`'s constructor depends on `IResourceStore`, `IScopeParser` and a logger, all of which come from DI.
- This validator runs at the authorize, token, device, CIBA and PAR endpoints. Keep it fast, and return `InvalidScopes` entries (which become `invalid_scope` errors) instead of throwing.
