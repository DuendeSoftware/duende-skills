# Custom `IResourceValidator` (Duende IdentityServer v8), wrapping the default

`IResourceValidator` validates the scopes and resource indicators a client requests at the authorize and token endpoints. In **v8** the method gained a `CancellationToken`:

```csharp
Task<ResourceValidationResult> ValidateRequestedResourcesAsync(
    ResourceValidationRequest request, CancellationToken cancellationToken);
```

v7-style implementations without the token won't compile.

## Decorator implementation

```csharp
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

    public async Task<ResourceValidationResult> ValidateRequestedResourcesAsync(
        ResourceValidationRequest request, CancellationToken cancellationToken)
    {
        // 1. Let the default validator do its normal work
        //    (scope existence, client allowed scopes, resource indicators, parsing)
        var result = await _inner.ValidateRequestedResourcesAsync(request, cancellationToken);
        if (!result.Succeeded)
        {
            return result;
        }

        // 2. Custom rules on top
        //    request.Client, request.Scopes, request.ResourceIndicators (RFC 8707)
        var scopes = result.Resources.ApiScopes.Select(s => s.Name).ToHashSet();

        if (scopes.Contains("admin") && scopes.Contains("public.read"))
        {
            _logger.LogWarning("Client {ClientId} requested incompatible scopes", request.Client.ClientId);
            var invalid = new ResourceValidationResult();
            invalid.InvalidScopes.Add("admin");
            return invalid;
        }

        return result;
    }
}
```

## Registration

```csharp
using Duende.IdentityServer.Validation;

var builder = WebApplication.CreateBuilder(args);

// Make the default implementation resolvable so it can be injected/wrapped
builder.Services.AddTransient<DefaultResourceValidator>();

builder.Services.AddIdentityServer()
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    // Replaces the IResourceValidator registration with the decorator
    .AddResourceValidator<CustomResourceValidator>();

var app = builder.Build();
app.UseIdentityServer();
app.UseAuthorization();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

## Notes

- Register `DefaultResourceValidator` as its concrete type; don't resolve `IResourceValidator` inside your validator (that would recurse into itself).
- Pass the `cancellationToken` through to the inner validator and any I/O (stores, databases).
- Return failures via `InvalidScopes` / `InvalidResourceIndicators` on `ResourceValidationResult` so IdentityServer produces a standard `invalid_scope`/`invalid_target` error.
- The validator runs per request — keep it fast; cache any lookups.
