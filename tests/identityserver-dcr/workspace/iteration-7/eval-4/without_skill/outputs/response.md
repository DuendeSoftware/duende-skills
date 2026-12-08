# Validating software statements in DCR

A software statement (RFC 7591 §2.3) is a signed JWT passed as `software_statement`. In Duende's DCR, the default validator exposes a `ValidateSoftwareStatementAsync` step you can override.

```csharp
using System.IdentityModel.Tokens.Jwt;
using Duende.IdentityServer.Configuration;
using Duende.IdentityServer.Configuration.Models;
using Duende.IdentityServer.Configuration.Models.DynamicClientRegistration;
using Duende.IdentityServer.Configuration.Validation.DynamicClientRegistration;
using Microsoft.IdentityModel.Protocols;
using Microsoft.IdentityModel.Protocols.OpenIdConnect;
using Microsoft.IdentityModel.Tokens;
using Microsoft.IdentityModel.JsonWebTokens;

public class SoftwareStatementValidator : DynamicClientRegistrationValidator
{
    private const string TrustedIssuer = "https://trusted-issuer.example.com";
    private static readonly ConfigurationManager<OpenIdConnectConfiguration> ConfigManager =
        new($"{TrustedIssuer}/.well-known/openid-configuration",
            new OpenIdConnectConfigurationRetriever(),
            new HttpDocumentRetriever { RequireHttps = true });

    public SoftwareStatementValidator(ILogger<DynamicClientRegistrationValidator> logger) : base(logger) { }

    protected override async Task<IStepResult> ValidateSoftwareStatementAsync(DynamicClientRegistrationContext context)
    {
        var statement = context.Request.SoftwareStatement;
        if (string.IsNullOrWhiteSpace(statement))
        {
            return await StepResult.Failure("A software_statement is required.",
                DynamicClientRegistrationErrors.InvalidSoftwareStatement);
        }

        var config = await ConfigManager.GetConfigurationAsync(CancellationToken.None);
        var handler = new JsonWebTokenHandler();
        var result = await handler.ValidateTokenAsync(statement, new TokenValidationParameters
        {
            ValidIssuer = TrustedIssuer,
            ValidateIssuer = true,
            ValidateAudience = false, // or set ValidAudience to your IdentityServer
            ValidateLifetime = true,
            RequireSignedTokens = true,
            IssuerSigningKeys = config.SigningKeys,
            ValidAlgorithms = new[] { "RS256", "PS256", "ES256" }
        });

        if (!result.IsValid)
        {
            return await StepResult.Failure("Invalid software_statement.",
                DynamicClientRegistrationErrors.InvalidSoftwareStatement);
        }

        // Claims in the statement take precedence over request values
        if (result.Claims.TryGetValue("software_name", out var name) && name is string softwareName)
        {
            context.Client.ClientName = softwareName;
        }

        return await StepResult.Success();
    }
}
```

Register it:

```csharp
builder.Services.AddIdentityServerConfiguration()
    .AddInMemoryClientConfigurationStore(); // EF in production
builder.Services.AddTransient<IDynamicClientRegistrationValidator, SoftwareStatementValidator>();
```

Notes:
- If the trusted issuer doesn't publish discovery, load its public key(s) from configuration (JWKS) instead.
- Always pin the issuer and allowed algorithms; never accept `alg: none`.
- Per RFC 7591, values in the software statement must override conflicting values in the plain request body — apply other claims (e.g. `redirect_uris`, `software_id`) the same way if you trust them.
- Exact type names (`StepResult`, `DynamicClientRegistrationErrors`) may differ slightly by version; match the base class in your installed package.
