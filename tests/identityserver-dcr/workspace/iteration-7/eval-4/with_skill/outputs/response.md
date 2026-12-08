# Software statement validation in DCR

Override `ValidateSoftwareStatementAsync` on a `DynamicClientRegistrationValidator` subclass. It runs first in the validation pipeline.

```csharp
using Duende.IdentityServer.Configuration.Configuration;
using Duende.IdentityServer.Configuration.Models.DynamicClientRegistration;
using Duende.IdentityServer.Configuration.Validation.DynamicClientRegistration;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Protocols;
using Microsoft.IdentityModel.Protocols.OpenIdConnect;
using Microsoft.IdentityModel.Tokens;

public class SoftwareStatementDcrValidator : DynamicClientRegistrationValidator
{
    private const string TrustedIssuer = "https://trusted-issuer.example.com";
    private readonly IConfigurationManager<OpenIdConnectConfiguration> _issuerConfig;

    public SoftwareStatementDcrValidator(
        IdentityServerConfigurationOptions options,
        ILogger<DynamicClientRegistrationValidator> logger) : base(options, logger)
    {
        _issuerConfig = new ConfigurationManager<OpenIdConnectConfiguration>(
            $"{TrustedIssuer}/.well-known/openid-configuration",
            new OpenIdConnectConfigurationRetriever());
    }

    protected override async Task<IStepResult> ValidateSoftwareStatementAsync(
        DynamicClientRegistrationContext context)
    {
        var softwareStatement = context.Request.SoftwareStatement;
        if (string.IsNullOrEmpty(softwareStatement))
        {
            return await StepResult.Failure("Software statement required", "invalid_software_statement");
        }

        var config = await _issuerConfig.GetConfigurationAsync(CancellationToken.None);

        var handler = new JsonWebTokenHandler();
        var result = await handler.ValidateTokenAsync(softwareStatement, new TokenValidationParameters
        {
            ValidIssuer = TrustedIssuer,
            ValidateIssuer = true,
            IssuerSigningKeys = config.SigningKeys,
            ValidateIssuerSigningKey = true,
            ValidateAudience = false,
            ValidateLifetime = true
        });

        if (!result.IsValid)
        {
            return await StepResult.Failure("Invalid software statement", "invalid_software_statement");
        }

        // Apply claims from the statement to the client being built
        var softwareName = result.ClaimsIdentity.FindFirst("software_name")?.Value;
        if (!string.IsNullOrEmpty(softwareName))
        {
            context.Client.ClientName = softwareName;
        }

        return await base.ValidateSoftwareStatementAsync(context);
    }
}
```

Note: `SetClientNameAsync` runs later and may set the name from the request's `client_name`; if the statement must win, also override `SetClientNameAsync` to keep the value (e.g. stash it in `context.Items` and reapply).

Registration:

```csharp
builder.Services.AddIdentityServerConfiguration();
builder.Services.AddTransient<IDynamicClientRegistrationValidator, SoftwareStatementDcrValidator>();
...
app.MapDynamicClientRegistration().RequireAuthorization("dcr");
```

Security: only trust keys of `https://trusted-issuer.example.com` (never keys embedded in the JWT itself), validate lifetime, and keep the endpoint behind an authorization policy.
