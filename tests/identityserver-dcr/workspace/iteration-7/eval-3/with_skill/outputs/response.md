# Custom DCR validator

Subclass `DynamicClientRegistrationValidator` (from `Duende.IdentityServer.Configuration`) and override its step methods. Each returns `Task<IStepResult>`; use `StepResult.Success()` / `StepResult.Failure(description)` (default error `invalid_client_metadata`).

```csharp
using Duende.IdentityServer.Configuration.Models.DynamicClientRegistration;
using Duende.IdentityServer.Configuration.Validation.DynamicClientRegistration;
using Duende.IdentityServer.Configuration.Configuration;
using Microsoft.Extensions.Logging;

public class StrictDcrValidator : DynamicClientRegistrationValidator
{
    public StrictDcrValidator(IdentityServerConfigurationOptions options,
        ILogger<DynamicClientRegistrationValidator> logger) : base(options, logger) { }

    // 1. Only authorization_code
    protected override async Task<IStepResult> SetGrantTypesAsync(DynamicClientRegistrationContext context)
    {
        var grantTypes = context.Request.GrantTypes;
        if (grantTypes == null || grantTypes.Count == 0 ||
            grantTypes.Any(gt => gt != "authorization_code"))
        {
            return await StepResult.Failure("Only the authorization_code grant type is allowed");
        }
        return await base.SetGrantTypesAsync(context);
    }

    // 2. HTTPS redirect URIs only
    protected override async Task<IStepResult> SetRedirectUrisAsync(DynamicClientRegistrationContext context)
    {
        var uris = context.Request.RedirectUris;
        if (uris == null || uris.Count == 0)
            return await StepResult.Failure("At least one redirect URI is required");

        if (uris.Any(u => !u.IsAbsoluteUri ||
                          !string.Equals(u.Scheme, Uri.UriSchemeHttps, StringComparison.OrdinalIgnoreCase)))
        {
            return await StepResult.Failure("Redirect URIs must use HTTPS");
        }
        return await base.SetRedirectUrisAsync(context);
    }

    // 3. Always require PKCE
    protected override async Task<IStepResult> SetPublicClientProperties(DynamicClientRegistrationContext context)
    {
        var result = await base.SetPublicClientProperties(context);
        if (result is not SuccessfulStep) return result;

        context.Client.RequirePkce = true;
        context.Client.AllowPlainTextPkce = false;
        return result;
    }
}
```

Register it after the configuration services:

```csharp
builder.Services.AddIdentityServerConfiguration();
builder.Services.AddTransient<IDynamicClientRegistrationValidator, StrictDcrValidator>();
```

And keep the endpoint secured: `app.MapDynamicClientRegistration().RequireAuthorization("dcr");`

Notes:
- Always call `base` so the default processing (populating `context.Client`) still runs.
- PKCE is set on `context.Client` after base processing so the request can't override it.
- Validation order: `ValidateSoftwareStatementAsync`, `SetGrantTypesAsync`, `SetRedirectUrisAsync`, `SetScopesAsync`, ... `SetPublicClientProperties`, `SetAccessTokenProperties`, ...
