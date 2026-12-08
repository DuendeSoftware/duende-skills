# Custom DCR validator

Duende's DCR pipeline uses `IDynamicClientRegistrationValidator`, with a default implementation `DynamicClientRegistrationValidator` that has many `protected virtual` steps (`ValidateGrantTypesAsync`, `ValidateRedirectUrisAsync`, etc.). Derive from it, override the steps, and register it.

```csharp
using Duende.IdentityServer.Configuration;
using Duende.IdentityServer.Configuration.Models;
using Duende.IdentityServer.Configuration.Models.DynamicClientRegistration;
using Duende.IdentityServer.Configuration.Validation.DynamicClientRegistration;
using Duende.IdentityServer.Models;
using Microsoft.Extensions.Logging;

public class StrictDcrValidator : DynamicClientRegistrationValidator
{
    public StrictDcrValidator(ILogger<DynamicClientRegistrationValidator> logger)
        : base(logger) { }

    protected override Task<IStepResult> ValidateGrantTypesAsync(DynamicClientRegistrationContext context)
    {
        var grantTypes = context.Request.GrantTypes;
        if (grantTypes == null || grantTypes.Count == 0 ||
            grantTypes.Any(g => g != OidcConstants.GrantTypes.AuthorizationCode))
        {
            return StepResult.Failure("Only the authorization_code grant type is allowed.",
                DynamicClientRegistrationErrors.InvalidClientMetadata);
        }

        context.Client.AllowedGrantTypes = GrantTypes.Code;
        return StepResult.Success();
    }

    protected override async Task<IStepResult> ValidateRedirectUrisAsync(DynamicClientRegistrationContext context)
    {
        var uris = context.Request.RedirectUris;
        if (uris == null || uris.Count == 0)
        {
            return await StepResult.Failure("At least one redirect_uri is required.",
                DynamicClientRegistrationErrors.InvalidRedirectUri);
        }

        foreach (var uri in uris)
        {
            if (!uri.IsAbsoluteUri || uri.Scheme != Uri.UriSchemeHttps || !string.IsNullOrEmpty(uri.Fragment))
            {
                return await StepResult.Failure($"Redirect URI '{uri}' must be an absolute HTTPS URI without a fragment.",
                    DynamicClientRegistrationErrors.InvalidRedirectUri);
            }
        }

        return await base.ValidateRedirectUrisAsync(context);
    }

    protected override async Task<IStepResult> SetClientDefaultsAsync(DynamicClientRegistrationContext context)
    {
        var result = await base.SetClientDefaultsAsync(context);
        context.Client.RequirePkce = true;
        context.Client.AllowPlainTextPkce = false;
        return result;
    }
}
```

Register it after `AddIdentityServerConfiguration`:

```csharp
builder.Services.AddIdentityServerConfiguration()
    .AddInMemoryClientConfigurationStore();

builder.Services.AddTransient<IDynamicClientRegistrationValidator, StrictDcrValidator>();
```

Notes:
- Exact method names/signatures (`ValidateGrantTypesAsync`, `ValidateRedirectUrisAsync`, `SetClientDefaultsAsync`) and `StepResult` helpers may vary by version — check the base class in your installed version and match signatures.
- PKCE is enforced on the resulting `Client` object (`RequirePkce = true`) — it's server-side policy, so don't let the request override it.
- Failures produce an RFC 7591 error response (`invalid_client_metadata` / `invalid_redirect_uri`) with HTTP 400.
