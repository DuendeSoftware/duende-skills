# Parsing and asserting claims in an issued access token

After you get the token from the in-process IdentityServer, decode it with `JsonWebTokenHandler`, or `JwtSecurityTokenHandler`, and assert on the claims. Ideally, also validate the signature against the server's JWKS.

## Package

```xml
<PackageReference Include="Microsoft.IdentityModel.JsonWebTokens" Version="8.*" />
<PackageReference Include="Duende.IdentityModel" Version="7.*" />
```

## Test

```csharp
using Duende.IdentityModel.Client;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

public class AccessTokenClaimsTests : IClassFixture<IdentityServerFactory>
{
    private readonly HttpClient _client;
    public AccessTokenClaimsTests(IdentityServerFactory factory) => _client = factory.CreateClient();

    private async Task<string> GetTokenAsync()
    {
        var response = await _client.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
        {
            Address = "/connect/token",
            ClientId = "test.client",
            ClientSecret = "test-secret",
            Scope = "api1"
        });
        Assert.False(response.IsError, response.Error);
        return response.AccessToken!;
    }

    [Fact]
    public async Task Token_contains_expected_claims()
    {
        var accessToken = await GetTokenAsync();

        var handler = new JsonWebTokenHandler();
        Assert.True(handler.CanReadToken(accessToken));
        var jwt = handler.ReadJsonWebToken(accessToken);

        // Header
        Assert.Equal("at+jwt", jwt.Typ);          // IdentityServer marks access tokens with typ "at+jwt"
        Assert.Equal("RS256", jwt.Alg);

        // Claims
        Assert.Equal("test.client", jwt.GetClaim("client_id").Value);
        Assert.Contains(jwt.Claims, c => c.Type == "scope" && c.Value == "api1");

        // Issuer: compare with the discovery document instead of hard-coding it
        var disco = await _client.GetDiscoveryDocumentAsync();
        Assert.False(disco.IsError, disco.Error);
        Assert.Equal(disco.Issuer, jwt.Issuer);

        // Lifetime
        Assert.True(jwt.ValidTo > DateTime.UtcNow);
        Assert.True(jwt.ValidTo <= DateTime.UtcNow.AddHours(1).AddMinutes(1));

        // Client credentials tokens have no user
        Assert.False(jwt.TryGetClaim("sub", out _));
    }

    [Fact]
    public async Task Token_signature_validates_against_jwks()
    {
        var accessToken = await GetTokenAsync();
        var disco = await _client.GetDiscoveryDocumentAsync();

        var keys = disco.KeySet!.Keys.Select(k => new JsonWebKey(System.Text.Json.JsonSerializer.Serialize(k)))
            .Cast<SecurityKey>().ToList();

        var result = await new JsonWebTokenHandler().ValidateTokenAsync(accessToken, new TokenValidationParameters
        {
            ValidIssuer = disco.Issuer,
            ValidateAudience = false,           // or ValidAudience = "my-api" if an ApiResource is configured
            IssuerSigningKeys = keys,
            ValidTypes = new[] { "at+jwt" }
        });

        Assert.True(result.IsValid, result.Exception?.Message);
        Assert.Equal("test.client", result.Claims["client_id"]);
    }
}
```

## Notes

- If several scopes are requested, the token holds a `scope` claim for each one, or a JSON array. `jwt.Claims` flattens these into separate `scope` claims, so use `Contains` instead of an equality check.
- An `aud` claim only appears if an `ApiResource` includes the scope. Assert `jwt.Audiences` contains `"my-api"` when you configure one.
- Get the issuer from discovery, or set `options.IssuerUri` in the test configuration. The TestServer base address is `http://localhost`, so a hard-coded `https://localhost:5001` won't match.
- `ReadJsonWebToken` only decodes the token. Use `ValidateTokenAsync` when you also want to check the signature.
