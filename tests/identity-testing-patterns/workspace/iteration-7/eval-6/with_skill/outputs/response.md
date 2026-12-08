# Checking the claims in an issued token

After the in-process IdentityServer returns a token, parse it with `JsonWebTokenHandler` and assert on its claims. For extra confidence, you can also **validate** the signature against the server's own JWKS, still entirely in memory.

## Setup

This assumes an `IdentityServerFactory : WebApplicationFactory<Program>` that hosts your IdentityServer project and registers a `test.service` client-credentials client allowed to request `api1`. It should also use `KeyManagement.Enabled = false` with `.AddDeveloperSigningCredential(persistKey: false)`.

Packages: `Microsoft.AspNetCore.Mvc.Testing`, `Duende.IdentityModel`, `Microsoft.IdentityModel.JsonWebTokens`.

## Test: read the token and check its claims

```csharp
using Duende.IdentityModel;
using Duende.IdentityModel.Client;
using Microsoft.IdentityModel.JsonWebTokens;

public class IssuedTokenClaimsTests : IClassFixture<IdentityServerFactory>
{
    private readonly HttpClient _client;

    public IssuedTokenClaimsTests(IdentityServerFactory factory) => _client = factory.CreateClient();

    private async Task<TokenResponse> RequestTokenAsync() =>
        await _client.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
        {
            Address = new Uri(_client.BaseAddress!, "connect/token").ToString(),
            ClientId = "test.service",
            ClientSecret = "test-secret",
            Scope = "api1"
        });

    [Fact]
    public async Task IssuedToken_ShouldContainExpectedClaims()
    {
        var tokenResponse = await RequestTokenAsync();
        Assert.False(tokenResponse.IsError, tokenResponse.Error);

        var jwt = new JsonWebTokenHandler().ReadJsonWebToken(tokenResponse.AccessToken);

        // client_id
        Assert.Equal("test.service", jwt.GetClaim(JwtClaimTypes.ClientId).Value);

        // scope: IdentityServer emits it as a JSON array, or as a space-separated string
        var scopes = jwt.Claims
            .Where(c => c.Type == JwtClaimTypes.Scope)
            .SelectMany(c => c.Value.Split(' ', StringSplitOptions.RemoveEmptyEntries))
            .ToList();
        Assert.Contains("api1", scopes);

        // issuer: matches the in-process host (TestServer uses http://localhost)
        var expectedIssuer = _client.BaseAddress!.GetLeftPart(UriPartial.Authority);
        Assert.Equal(expectedIssuer, jwt.Issuer);

        // Other useful checks
        Assert.Equal("at+jwt", jwt.Typ);
        Assert.True(jwt.ValidTo > DateTime.UtcNow);
        Assert.False(jwt.TryGetClaim(JwtClaimTypes.Subject, out _)); // no user in client credentials
    }
}
```

Instead of computing the expected issuer, you can take it from discovery: `var disco = await _client.GetDiscoveryDocumentAsync(); Assert.Equal(disco.Issuer, jwt.Issuer);`. Because IdentityServer derives the issuer from the request host, this is the most robust check.

## Optional: also validate the signature

`ReadJsonWebToken` doesn't verify anything. To prove the token is properly signed and has the right issuer and lifetime, load the JWKS from the in-process server:

```csharp
using Microsoft.IdentityModel.Tokens;

[Fact]
public async Task IssuedToken_ShouldValidateAgainstJwks()
{
    var disco = await _client.GetDiscoveryDocumentAsync();
    Assert.False(disco.IsError, disco.Error);

    var tokenResponse = await RequestTokenAsync();

    var jwksJson = await _client.GetStringAsync(disco.JwksUri);
    var keys = new JsonWebKeySet(jwksJson).GetSigningKeys();

    var result = await new JsonWebTokenHandler().ValidateTokenAsync(
        tokenResponse.AccessToken,
        new TokenValidationParameters
        {
            ValidIssuer = disco.Issuer,
            ValidateAudience = false,   // set ValidAudience if an ApiResource is configured for api1
            IssuerSigningKeys = keys,
            ValidTypes = ["at+jwt"]
        });

    Assert.True(result.IsValid, result.Exception?.Message);
    Assert.Equal("test.service", result.Claims[JwtClaimTypes.ClientId]);
}
```

## Notes

- **Audience:** `aud` is only present if an `ApiResource` includes the `api1` scope. If you configure one (for example `my-api`), assert `Assert.Contains("my-api", jwt.Audiences)`.
- **Issuer:** don't hard-code `https://localhost:5001` as the issuer. Get it from the test client's base address or the discovery document.
- **Signing keys:** keep `KeyManagement.Enabled = false` with a non-persisted developer signing key in tests, so the keys are predictable and nothing is written to disk.
