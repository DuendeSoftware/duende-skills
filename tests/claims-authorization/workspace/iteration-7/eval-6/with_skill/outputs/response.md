# Token exchange extension grant with custom claims

## Validator

```csharp
using System.Security.Claims;
using Duende.IdentityModel;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Validation;

public sealed class TokenExchangeGrantValidator : IExtensionGrantValidator
{
    private const string AccessTokenType = "urn:ietf:params:oauth:token-type:access_token";

    private readonly ITokenValidator _tokenValidator;
    private readonly IUserRepository _users;
    private readonly ILogger<TokenExchangeGrantValidator> _logger;

    public TokenExchangeGrantValidator(
        ITokenValidator tokenValidator,
        IUserRepository users,
        ILogger<TokenExchangeGrantValidator> logger)
    {
        _tokenValidator = tokenValidator;
        _users = users;
        _logger = logger;
    }

    public string GrantType => OidcConstants.GrantTypes.TokenExchange; // "urn:ietf:params:oauth:grant-type:token-exchange"

    public async Task ValidateAsync(ExtensionGrantValidationContext context)
    {
        var subjectToken = context.Request.Raw.Get(OidcConstants.TokenRequest.SubjectToken);
        var subjectTokenType = context.Request.Raw.Get(OidcConstants.TokenRequest.SubjectTokenType);

        if (string.IsNullOrWhiteSpace(subjectToken))
        {
            context.Result = new GrantValidationResult(TokenRequestErrors.InvalidRequest, "subject_token is required");
            return;
        }
        if (subjectTokenType != AccessTokenType)
        {
            context.Result = new GrantValidationResult(TokenRequestErrors.InvalidRequest, "unsupported subject_token_type");
            return;
        }

        // Validate the incoming access token (signature, lifetime, issuer)
        var validation = await _tokenValidator.ValidateAccessTokenAsync(subjectToken);
        if (validation.IsError)
        {
            _logger.LogInformation("Token exchange: subject_token invalid: {Error}", validation.Error);
            context.Result = new GrantValidationResult(TokenRequestErrors.InvalidGrant, "subject_token validation failed");
            return;
        }

        var sub = validation.Claims.FirstOrDefault(c => c.Type == JwtClaimTypes.Subject)?.Value;
        if (sub is null)
        {
            context.Result = new GrantValidationResult(TokenRequestErrors.InvalidGrant, "no subject claim");
            return;
        }

        var user = await _users.FindBySubjectIdAsync(sub);
        if (user is not { IsEnabled: true })
        {
            context.Result = new GrantValidationResult(TokenRequestErrors.InvalidGrant, "user not found or inactive");
            return;
        }

        var originalClientId = validation.Client?.ClientId
            ?? validation.Claims.FirstOrDefault(c => c.Type == JwtClaimTypes.ClientId)?.Value
            ?? "unknown";

        var customClaims = new List<Claim>
        {
            new("exchange_source", "token-exchange"),
            new("original_client", originalClientId),
        };

        // Optional RFC 8693 delegation: record the actor (the client doing the exchange)
        // as a JSON "act" claim.
        // customClaims.Add(new Claim(JwtClaimTypes.Actor,
        //     $$"""{"client_id":"{{context.Request.Client.ClientId}}"}""",
        //     IdentityServerConstants.ClaimValueTypes.Json));

        context.Result = new GrantValidationResult(
            subject: sub,
            authenticationMethod: GrantType,
            claims: customClaims);
    }
}
```

The claims you pass to `GrantValidationResult` become part of the subject principal. After that, `IProfileService.GetProfileDataAsync` runs and decides what goes into the access token, and those custom claims are in `context.Subject.Claims`.

## Making the custom claims reach the token

Because the profile service builds the issued claims, either declare the claim types in `UserClaims` or copy them across in the profile service:

```csharp
public sealed class ExchangeAwareProfileService(ILogger<ExchangeAwareProfileService> logger)
    : DefaultProfileService(logger)
{
    private static readonly string[] ExchangeClaimTypes = ["exchange_source", "original_client", "act"];

    public override async Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        await base.GetProfileDataAsync(context);   // requested claims from Subject

        // Always carry the exchange provenance claims into the access token
        if (context.Caller == IdentityServerConstants.ProfileDataCallers.ClaimsProviderAccessToken)
        {
            context.IssuedClaims.AddRange(
                context.Subject.Claims.Where(c => ExchangeClaimTypes.Contains(c.Type)));
        }
    }
}
```

Alternatively, declare `UserClaims = { "original_client", "exchange_source" }` on the downstream API scope and use `AddRequestedClaims`.

## Registration and client

```csharp
builder.Services.AddIdentityServer(options => options.EmitStaticAudienceClaim = true)
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddTestUsers(TestUsers.Users)
    .AddProfileService<ExchangeAwareProfileService>()
    .AddExtensionGrantValidator<TokenExchangeGrantValidator>();
```

```csharp
public static IEnumerable<ApiScope> ApiScopes =>
[
    new ApiScope("api1", "My API"),
    new ApiScope("api2", "Downstream API") { UserClaims = { "original_client", "exchange_source" } }
];

// in Clients
new Client
{
    ClientId = "api1.exchange",
    ClientSecrets = { new Secret("secret".Sha256()) },
    AllowedGrantTypes = { OidcConstants.GrantTypes.TokenExchange },
    AllowedScopes = { "api2" }
}
```

## Request

```http
POST /connect/token
grant_type=urn:ietf:params:oauth:grant-type:token-exchange
&client_id=api1.exchange&client_secret=secret
&subject_token=<incoming access token>
&subject_token_type=urn:ietf:params:oauth:token-type:access_token
&scope=api2
```

## Notes

- Return a failed `GrantValidationResult` (`InvalidRequest` or `InvalidGrant`) rather than throwing exceptions.
- Validate that the incoming token's audience or scope is one you allow to be exchanged, to stop arbitrary tokens being swapped up.
- Keep the profile service's `IsActiveAsync` meaningful, because it also runs for extension grants.
