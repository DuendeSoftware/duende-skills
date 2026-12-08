# Token exchange extension grant

## Validator
```csharp
using System.Security.Claims;
using Duende.IdentityModel;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Validation;

public class TokenExchangeGrantValidator(ITokenValidator tokenValidator, ILogger<TokenExchangeGrantValidator> logger)
    : IExtensionGrantValidator
{
    public string GrantType => OidcConstants.GrantTypes.TokenExchange; // urn:ietf:params:oauth:grant-type:token-exchange

    public async Task ValidateAsync(ExtensionGrantValidationContext context)
    {
        var form = context.Request.Raw;
        var subjectToken = form.Get(OidcConstants.TokenRequest.SubjectToken);
        var subjectTokenType = form.Get(OidcConstants.TokenRequest.SubjectTokenType);

        if (string.IsNullOrEmpty(subjectToken) ||
            subjectTokenType != OidcConstants.TokenTypeIdentifiers.AccessToken)
        {
            context.Result = new GrantValidationResult(TokenRequestErrors.InvalidRequest, "Invalid subject_token");
            return;
        }

        var result = await tokenValidator.ValidateAccessTokenAsync(subjectToken);
        if (result.IsError)
        {
            context.Result = new GrantValidationResult(TokenRequestErrors.InvalidGrant, "subject_token invalid");
            return;
        }

        var sub = result.Claims.FirstOrDefault(c => c.Type == JwtClaimTypes.Subject)?.Value;
        var originalClientId = result.Claims.First(c => c.Type == JwtClaimTypes.ClientId).Value;

        // Custom claims for the new token
        var customClaims = new List<Claim>
        {
            new("original_client_id", originalClientId),
        };

        if (sub is not null)
        {
            // Delegation style: act claim (RFC 8693)
            var act = new { client_id = context.Request.ClientId };
            customClaims.Add(new Claim(JwtClaimTypes.Actor,
                System.Text.Json.JsonSerializer.Serialize(act),
                IdentityServerConstants.ClaimValueTypes.Json));

            context.Result = new GrantValidationResult(
                subject: sub,
                authenticationMethod: GrantType,
                claims: customClaims);
        }
        else
        {
            // subject token was a client-credentials token – issue client token
            context.Request.ClientClaims.Add(new Claim("original_client_id", originalClientId));
            context.Result = new GrantValidationResult(customResponse: null);
        }
    }
}
```

## Getting claims into the token
Claims passed to `GrantValidationResult` land on the subject principal. They are **not** automatically copied into the access token: the token pipeline calls the profile service, which filters by requested claim types. Two options:

1. Profile service that passes them through for this grant:
```csharp
public class ProfileService : IProfileService
{
    public Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        if (context.ValidatedRequest is ValidatedTokenRequest { GrantType: OidcConstants.GrantTypes.TokenExchange })
        {
            var passthrough = context.Subject.Claims
                .Where(c => c.Type is "original_client_id" or JwtClaimTypes.Actor);
            context.IssuedClaims.AddRange(passthrough);
        }
        return Task.CompletedTask;
    }
    public Task IsActiveAsync(IsActiveContext context) { context.IsActive = true; return Task.CompletedTask; }
}
```
2. Or declare `original_client_id` in the API scope's `UserClaims` and use `context.AddRequestedClaims(context.Subject.Claims)`.

For the client-token branch, `ClientClaims` are emitted with the client's `ClientClaimsPrefix` (default `client_`), so set `ClientClaimsPrefix = ""` on that client if needed.

## Client and registration
```csharp
new Client
{
    ClientId = "api1.exchanger",
    ClientSecrets = { new Secret("secret".Sha256()) },
    AllowedGrantTypes = { OidcConstants.GrantTypes.TokenExchange },
    AllowedScopes = { "api2" }
}

builder.Services.AddIdentityServer(...)
    // ...
    .AddExtensionGrantValidator<TokenExchangeGrantValidator>()
    .AddProfileService<ProfileService>();
```

## Request
```
POST /connect/token
grant_type=urn:ietf:params:oauth:grant-type:token-exchange
&subject_token=<incoming access token>
&subject_token_type=urn:ietf:params:oauth:token-type:access_token
&scope=api2
&client_id=api1.exchanger&client_secret=secret
```
Security: validate audience of the incoming token, restrict which clients may exchange, and limit downstream scopes.
