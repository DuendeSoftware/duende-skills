# Validating software statements in DCR

Override `ValidateSoftwareStatementAsync` in a `DynamicClientRegistrationValidator`. Reject missing statements, validate signature/issuer/lifetime against trusted keys from `https://trusted-issuer.example.com`, then apply `software_name`.

```bash
dotnet add package Duende.IdentityServer.Configuration
dotnet add package Microsoft.IdentityModel.JsonWebTokens
dotnet add package Microsoft.IdentityModel.Protocols.OpenIdConnect
```

```csharp
using Duende.IdentityServer.Configuration.Validation.DynamicClientRegistration;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Protocols;
using Microsoft.IdentityModel.Protocols.OpenIdConnect;
using Microsoft.IdentityModel.Tokens;

public class SoftwareStatementDcrValidator : DynamicClientRegistrationValidator
{
    private const string TrustedIssuer = "https://trusted-issuer.example.com";

    private static readonly ConfigurationManager<OpenIdConnectConfiguration> _configManager =
        new($"{TrustedIssuer}/.well-known/openid-configuration",
            new OpenIdConnectConfigurationRetriever(),
            new HttpDocumentRetriever { RequireHttps = true });

    private readonly ILogger<SoftwareStatementDcrValidator> _logger;

    public SoftwareStatementDcrValidator(
        IdentityServerConfigurationOptions options,
        ILogger<DynamicClientRegistrationValidator> baseLogger,
        ILogger<SoftwareStatementDcrValidator> logger) : base(options, baseLogger)
    {
        _logger = logger;
    }

    protected override async Task ValidateSoftwareStatementAsync(
        DynamicClientRegistrationContext context)
    {
        var softwareStatement = context.Request.SoftwareStatement;
        if (string.IsNullOrWhiteSpace(softwareStatement))
        {
            context.SetError("Software statement required");
            return;
        }

        var config = await _configManager.GetConfigurationAsync(CancellationToken.None);

        var handler = new JsonWebTokenHandler();
        var result = await handler.ValidateTokenAsync(softwareStatement, new TokenValidationParameters
        {
            ValidIssuer = TrustedIssuer,
            ValidateIssuer = true,
            IssuerSigningKeys = config.SigningKeys,
            ValidateIssuerSigningKey = true,
            RequireSignedTokens = true,
            ValidateLifetime = true,
            RequireExpirationTime = true,
            ValidateAudience = false, // or set ValidAudience to your issuer if statements carry aud
            ClockSkew = TimeSpan.FromMinutes(1),
            ValidAlgorithms = [SecurityAlgorithms.RsaSha256, SecurityAlgorithms.EcdsaSha256, SecurityAlgorithms.RsaSsaPssSha256]
        });

        if (!result.IsValid)
        {
            _logger.LogWarning(result.Exception, "Invalid software statement");
            context.SetError("Invalid software statement");
            return;
        }

        var softwareName = result.ClaimsIdentity.FindFirst("software_name")?.Value;
        if (string.IsNullOrWhiteSpace(softwareName))
        {
            context.SetError("Software statement must contain software_name");
            return;
        }

        // Statement values take precedence over self-asserted request metadata
        context.Client.ClientName = softwareName;

        await base.ValidateSoftwareStatementAsync(context);
    }
}
```

If the trusted issuer publishes only a JWKS (no discovery doc), fetch `JsonWebKeySet` from its `jwks_uri` and use `jwks.GetSigningKeys()`, caching it; or pin known public keys from configuration.

## Registration

```csharp
builder.Services.AddIdentityServerConfiguration()
    .AddDynamicClientRegistrationValidator<SoftwareStatementDcrValidator>();

app.MapDynamicClientRegistration().RequireAuthorization("dcr");
```

## Notes
- Only trust statements signed by keys from the trusted issuer; never accept unsigned (`alg: none`) tokens.
- The software statement complements, not replaces, endpoint authorization on `/connect/dcr`.
- You can apply other claims too (redirect_uris, grant_types, logo_uri) and override request values with them.
