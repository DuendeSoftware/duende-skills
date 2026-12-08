# RFC 8693 token exchange (delegation)

## Extension grant validator

```csharp
using System.Security.Claims;
using System.Text.Json;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Validation;
using Duende.IdentityModel;

public class TokenExchangeGrantValidator : IExtensionGrantValidator
{
    private readonly ITokenValidator _validator;

    public TokenExchangeGrantValidator(ITokenValidator validator) => _validator = validator;

    public string GrantType => OidcConstants.GrantTypes.TokenExchange; // urn:ietf:params:oauth:grant-type:token-exchange

    public async Task ValidateAsync(ExtensionGrantValidationContext context)
    {
        context.Result = new GrantValidationResult(TokenRequestErrors.InvalidRequest);

        var subjectToken = context.Request.Raw.Get(OidcConstants.TokenRequest.SubjectToken);
        var subjectTokenType = context.Request.Raw.Get(OidcConstants.TokenRequest.SubjectTokenType);

        if (string.IsNullOrWhiteSpace(subjectToken) ||
            subjectTokenType != OidcConstants.TokenTypeIdentifiers.AccessToken)
            return;

        var result = await _validator.ValidateAccessTokenAsync(subjectToken);
        if (result.IsError)
        {
            context.Result = new GrantValidationResult(TokenRequestErrors.InvalidGrant);
            return;
        }

        var sub = result.Claims.FirstOrDefault(c => c.Type == JwtClaimTypes.Subject)?.Value;
        if (sub is null) return;

        var clientId = context.Request.ClientId;

        // Build the act claim: current actor, nesting any existing act from the subject token
        var actObj = new Dictionary<string, object> { ["client_id"] = clientId };
        var existingAct = result.Claims.FirstOrDefault(c => c.Type == JwtClaimTypes.Actor)?.Value;
        if (existingAct != null)
            actObj["act"] = JsonSerializer.Deserialize<JsonElement>(existingAct);

        var actClaim = new Claim(JwtClaimTypes.Actor,
            JsonSerializer.Serialize(actObj),
            IdentityServerConstants.ClaimValueTypes.Json);

        // Delegation: subject stays the user, actor = api_gateway
        context.Result = new GrantValidationResult(
            subject: sub,
            authenticationMethod: GrantType,
            claims: new[] { actClaim });
    }
}
```

The `act` claim must reach the access token. Either use a profile service that passes it through, e.g.:

```csharp
public class TokenExchangeProfileService : DefaultProfileService
{
    public TokenExchangeProfileService(ILogger<DefaultProfileService> l) : base(l) { }

    public override async Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        await base.GetProfileDataAsync(context);
        var act = context.Subject.FindFirst(JwtClaimTypes.Actor);
        if (act != null) context.IssuedClaims.Add(act);
    }
}
```

## Client + registration

```csharp
new Client
{
    ClientId = "api_gateway",
    ClientName = "API Gateway",
    AllowedGrantTypes = { OidcConstants.GrantTypes.TokenExchange },
    ClientSecrets = { new Secret("api_gateway_secret".Sha256()) },
    AllowedScopes = { "api1" }
}
```

```csharp
builder.Services.AddIdentityServer()
    // ... clients (including api_gateway), scopes, resources ...
    .AddExtensionGrantValidator<TokenExchangeGrantValidator>()
    .AddProfileService<TokenExchangeProfileService>();
```

## Request

```
POST /connect/token
grant_type=urn:ietf:params:oauth:grant-type:token-exchange
&subject_token=<user access token>
&subject_token_type=urn:ietf:params:oauth:token-type:access_token
&scope=api1
&client_id=api_gateway&client_secret=...
```

Resulting token: `sub` = user, `client_id` = api_gateway, `act` = `{"client_id":"api_gateway"}` (nested for multi-hop chains). For impersonation you'd omit `act`; here we deliberately include it. Consider also validating that the subject token's audience includes the gateway.
