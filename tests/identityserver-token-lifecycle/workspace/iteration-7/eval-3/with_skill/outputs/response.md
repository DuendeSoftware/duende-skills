# Token exchange (RFC 8693) with delegation

## TokenExchangeGrantValidator.cs

```csharp
using System.Security.Claims;
using System.Text.Json;
using Duende.IdentityModel;
using Duende.IdentityServer;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Validation;

public class TokenExchangeGrantValidator : IExtensionGrantValidator
{
    private readonly ITokenValidator _validator;

    public TokenExchangeGrantValidator(ITokenValidator validator) => _validator = validator;

    public string GrantType => OidcConstants.GrantTypes.TokenExchange;

    public async Task ValidateAsync(ExtensionGrantValidationContext context)
    {
        // default: fail
        context.Result = new GrantValidationResult(TokenRequestErrors.InvalidRequest);

        var customResponse = new Dictionary<string, object>
        {
            { OidcConstants.TokenResponse.IssuedTokenType, OidcConstants.TokenTypeIdentifiers.AccessToken }
        };

        var subjectToken = context.Request.Raw.Get(OidcConstants.TokenRequest.SubjectToken);
        var subjectTokenType = context.Request.Raw.Get(OidcConstants.TokenRequest.SubjectTokenType);

        if (string.IsNullOrWhiteSpace(subjectToken)) return;
        if (!string.Equals(subjectTokenType, OidcConstants.TokenTypeIdentifiers.AccessToken)) return;

        var validationResult = await _validator.ValidateAccessTokenAsync(subjectToken);
        if (validationResult.IsError)
        {
            context.Result = new GrantValidationResult(TokenRequestErrors.InvalidGrant);
            return;
        }

        var sub = validationResult.Claims.FirstOrDefault(c => c.Type == JwtClaimTypes.Subject)?.Value;
        var clientId = validationResult.Claims.FirstOrDefault(c => c.Type == JwtClaimTypes.ClientId)?.Value;
        if (sub is null || clientId is null) return; // user token required

        // Delegation: keep the original client id, record the acting party in "act"
        var actorClientId = context.Request.Client.ClientId; // api_gateway
        context.Request.ClientId = clientId;

        var actor = new Dictionary<string, object> { ["client_id"] = actorClientId };

        // preserve any existing chain (nested act)
        var existingAct = validationResult.Claims.FirstOrDefault(c => c.Type == JwtClaimTypes.Actor)?.Value;
        if (existingAct is not null)
        {
            actor["act"] = JsonSerializer.Deserialize<JsonElement>(existingAct);
        }

        var actClaim = new Claim(JwtClaimTypes.Actor,
            JsonSerializer.Serialize(actor),
            IdentityServerConstants.ClaimValueTypes.Json);

        context.Result = new GrantValidationResult(
            subject: sub,
            authenticationMethod: GrantType,
            claims: new[] { actClaim },
            customResponse: customResponse);
    }
}
```

## ProfileService.cs (needed to emit `act`)

```csharp
using Duende.IdentityModel;
using Duende.IdentityServer.Extensions;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;

public class ProfileService : IProfileService
{
    public Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        // normal user claims, filtered by requested scopes
        context.AddRequestedClaims(context.Subject.Claims);

        if (context.Subject.GetAuthenticationMethod() == OidcConstants.GrantTypes.TokenExchange)
        {
            var act = context.Subject.FindFirst(JwtClaimTypes.Actor);
            if (act != null) context.IssuedClaims.Add(act);
        }
        return Task.CompletedTask;
    }

    public Task IsActiveAsync(IsActiveContext context)
    {
        context.IsActive = true;
        return Task.CompletedTask;
    }
}
```

## Program.cs changes

```csharp
using Duende.IdentityModel;
using Duende.IdentityServer.Models;

builder.Services.AddIdentityServer()
    .AddInMemoryClients(new List<Client>
    {
        // ... existing clients ...
        new Client
        {
            ClientId = "api_gateway",
            ClientName = "API Gateway",
            AllowedGrantTypes = { OidcConstants.GrantTypes.TokenExchange }, // urn:ietf:params:oauth:grant-type:token-exchange
            ClientSecrets = { new Secret("api_gateway_secret".Sha256()) },
            AllowedScopes = { "api1" },
            AccessTokenLifetime = 300
        }
    })
    // ... scopes, resources, users ...
    .AddExtensionGrantValidator<TokenExchangeGrantValidator>()
    .AddProfileService<ProfileService>();
```

## Calling it

```http
POST /connect/token
grant_type=urn:ietf:params:oauth:grant-type:token-exchange
&client_id=api_gateway&client_secret=api_gateway_secret
&subject_token=<user access token>
&subject_token_type=urn:ietf:params:oauth:token-type:access_token
&scope=api1
```

Resulting token: `sub` = user, `client_id` = original front-end client, `act` = `{"client_id":"api_gateway"}`. Downstream APIs can inspect `act` for the call chain. (Impersonation would omit `act`.) Consider adding `subject_token` to `options.Logging.TokenRequestSensitiveValuesFilter` to keep it out of logs.
