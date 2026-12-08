# Custom DCR validator: auth code only, HTTPS redirects, PKCE required

```csharp
using Duende.IdentityServer.Configuration.Validation.DynamicClientRegistration;
using Duende.IdentityServer.Models;

public class CustomDcrValidator : DynamicClientRegistrationValidator
{
    // Pass-through constructor matching the base class (DI-provided dependencies)
    public CustomDcrValidator(
        Duende.IdentityServer.Configuration.Configuration.IdentityServerConfigurationOptions options,
        ILogger<DynamicClientRegistrationValidator> logger)
        : base(options, logger) { }

    protected override Task ValidateGrantTypesAsync(DynamicClientRegistrationContext context)
    {
        var grantTypes = context.Request.GrantTypes;

        // Default to authorization_code when omitted, reject anything else
        if (grantTypes == null || grantTypes.Count == 0)
        {
            grantTypes = ["authorization_code"];
            context.Request.GrantTypes = grantTypes;
        }

        if (grantTypes.Any(gt => gt != "authorization_code"))
        {
            context.SetError("Only the authorization_code grant type is allowed");
            return Task.CompletedTask;
        }

        return base.ValidateGrantTypesAsync(context);
    }

    protected override Task ValidateRedirectUrisAsync(DynamicClientRegistrationContext context)
    {
        var uris = context.Request.RedirectUris;

        if (uris == null || uris.Count == 0)
        {
            context.SetError("At least one redirect URI is required");
            return Task.CompletedTask;
        }

        if (uris.Any(u => u.Scheme != Uri.UriSchemeHttps))
        {
            context.SetError("Redirect URIs must use HTTPS");
            return Task.CompletedTask;
        }

        return base.ValidateRedirectUrisAsync(context);
    }

    protected override Task SetClientDefaultsAsync(DynamicClientRegistrationContext context)
    {
        var client = context.Client;
        client.RequirePkce = true;
        client.AllowPlainTextPkce = false;
        client.AllowOfflineAccess = false;
        client.AccessTokenLifetime = 300;

        return base.SetClientDefaultsAsync(context);
    }
}
```

(Redirect URIs are `Uri` objects in the request model; if your version exposes strings, use `u.StartsWith("https://", StringComparison.OrdinalIgnoreCase)` instead. Match the base constructor of your installed version.)

Setting `RequirePkce` in `SetClientDefaultsAsync` (after base validation) ensures PKCE can't be turned off by request metadata. If you want, also override `ValidateResponseTypesAsync` to only allow `code`.

## Registration

```csharp
builder.Services.AddIdentityServerConfiguration()
    .AddDynamicClientRegistrationValidator<CustomDcrValidator>();

// ...
app.MapDynamicClientRegistration().RequireAuthorization("dcr");
```

Requires the `Duende.IdentityServer.Configuration` package, and the endpoint should be protected by an authorization policy (JWT bearer + `IdentityServer.Configuration` scope) — the validator restricts *what* can be registered, the policy restricts *who* can register.
