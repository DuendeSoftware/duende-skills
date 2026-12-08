# Self-signed JWTs for API tests

Generate one static RSA key in the test project. Use it to sign tokens, and tell the API's JwtBearer handler to trust it instead of fetching keys from the authority.

## Test packages

```xml
<PackageReference Include="Microsoft.AspNetCore.Mvc.Testing" Version="10.0.0" />
<PackageReference Include="System.IdentityModel.Tokens.Jwt" Version="8.*" />
<PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.12.0" />
<PackageReference Include="xunit" Version="2.9.2" />
<PackageReference Include="xunit.runner.visualstudio" Version="2.8.2" />
```

## TestTokenFactory

```csharp
using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Security.Cryptography;
using Microsoft.IdentityModel.Tokens;

public static class TestTokenFactory
{
    public const string Issuer = "https://test-issuer";
    public const string Audience = "my-api";

    // Static key: created once per test run and shared by the factory and the API
    private static readonly RSA Rsa = RSA.Create(2048);
    public static readonly RsaSecurityKey SigningKey = new(Rsa) { KeyId = "test-key" };
    private static readonly SigningCredentials Credentials = new(SigningKey, SecurityAlgorithms.RsaSha256);

    public static string CreateToken(
        IEnumerable<Claim>? claims = null,
        string? audience = Audience,
        string issuer = Issuer,
        DateTime? expires = null,
        DateTime? notBefore = null,
        SigningCredentials? credentials = null)
    {
        var allClaims = new List<Claim> { new("sub", "test-user"), new("jti", Guid.NewGuid().ToString()) };
        if (claims != null) allClaims.AddRange(claims);

        var now = DateTime.UtcNow;
        var token = new JwtSecurityToken(
            issuer: issuer,
            audience: audience,
            claims: allClaims,
            notBefore: notBefore ?? now.AddMinutes(-1),
            expires: expires ?? now.AddMinutes(10),
            signingCredentials: credentials ?? Credentials);
        token.Header["typ"] = "at+jwt";

        return new JwtSecurityTokenHandler().WriteToken(token);
    }

    public static string CreateToken(params (string Type, string Value)[] claims) =>
        CreateToken(claims.Select(c => new Claim(c.Type, c.Value)));
}
```

Each scope is added as its own `scope` claim, which works with `RequireClaim("scope", "api1")`.

## Factory: trust the test key

```csharp
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.IdentityModel.Tokens;

public class ApiFactory : WebApplicationFactory<Program>
{
    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.ConfigureTestServices(services =>
        {
            services.PostConfigure<JwtBearerOptions>("Bearer", options =>
            {
                // Never call the real authority for discovery or JWKS
                options.Authority = null;
                options.MetadataAddress = null!;
                options.Configuration = new Microsoft.IdentityModel.Protocols.OpenIdConnect.OpenIdConnectConfiguration
                {
                    Issuer = TestTokenFactory.Issuer
                };
                options.Configuration.SigningKeys.Add(TestTokenFactory.SigningKey);
                options.RequireHttpsMetadata = false;

                options.TokenValidationParameters = new TokenValidationParameters
                {
                    ValidateIssuer = true,
                    ValidIssuer = TestTokenFactory.Issuer,
                    ValidateAudience = true,
                    ValidAudience = TestTokenFactory.Audience,
                    ValidateLifetime = true,
                    ClockSkew = TimeSpan.Zero,
                    ValidateIssuerSigningKey = true,
                    IssuerSigningKey = TestTokenFactory.SigningKey,
                    NameClaimType = "sub",
                    RoleClaimType = "role",
                };
            });
        });
    }
}
```

Setting `options.Configuration` to a fixed value means the handler never makes an HTTP call to `https://localhost:5001`.

## Tests

```csharp
using System.Net;
using System.Net.Http.Headers;
using System.Security.Claims;
using System.Security.Cryptography;
using Microsoft.IdentityModel.Tokens;

public class JwtApiTests : IClassFixture<ApiFactory>
{
    private readonly HttpClient _client;
    public JwtApiTests(ApiFactory factory) => _client = factory.CreateClient();

    private Task<HttpResponseMessage> Send(HttpMethod method, string url, string? token)
    {
        var req = new HttpRequestMessage(method, url);
        if (token != null) req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
        return _client.SendAsync(req);
    }

    [Fact]
    public async Task Valid_token_with_scope_returns_200()
    {
        var token = TestTokenFactory.CreateToken(("scope", "api1"));
        var res = await Send(HttpMethod.Get, "/api/products", token);
        Assert.Equal(HttpStatusCode.OK, res.StatusCode);
    }

    [Fact]
    public async Task Admin_role_can_delete()
    {
        var token = TestTokenFactory.CreateToken(("role", "admin"));
        var res = await Send(HttpMethod.Delete, "/api/products/1", token);
        Assert.Equal(HttpStatusCode.NoContent, res.StatusCode);
    }

    [Fact]
    public async Task Missing_token_returns_401() =>
        Assert.Equal(HttpStatusCode.Unauthorized, (await Send(HttpMethod.Get, "/api/products", null)).StatusCode);

    [Fact]
    public async Task Wrong_audience_returns_401()
    {
        var token = TestTokenFactory.CreateToken(new[] { new Claim("scope", "api1") }, audience: "other-api");
        Assert.Equal(HttpStatusCode.Unauthorized, (await Send(HttpMethod.Get, "/api/products", token)).StatusCode);
    }

    [Fact]
    public async Task Expired_token_returns_401()
    {
        var token = TestTokenFactory.CreateToken(new[] { new Claim("scope", "api1") },
            notBefore: DateTime.UtcNow.AddHours(-2), expires: DateTime.UtcNow.AddHours(-1));
        Assert.Equal(HttpStatusCode.Unauthorized, (await Send(HttpMethod.Get, "/api/products", token)).StatusCode);
    }

    [Fact]
    public async Task Token_signed_with_unknown_key_returns_401()
    {
        var otherKey = new RsaSecurityKey(RSA.Create(2048)) { KeyId = "rogue" };
        var token = TestTokenFactory.CreateToken(new[] { new Claim("scope", "api1") },
            credentials: new SigningCredentials(otherKey, SecurityAlgorithms.RsaSha256));
        Assert.Equal(HttpStatusCode.Unauthorized, (await Send(HttpMethod.Get, "/api/products", token)).StatusCode);
    }

    [Fact]
    public async Task Missing_scope_returns_403()
    {
        var token = TestTokenFactory.CreateToken();
        Assert.Equal(HttpStatusCode.Forbidden, (await Send(HttpMethod.Get, "/api/products", token)).StatusCode);
    }
}
```

## Notes

- Keep the key `static` so the API and the token factory use the same instance. Don't commit a real private key.
- This tests the real JwtBearer validation pipeline, so it covers more than a fake auth handler: signature, issuer, audience and lifetime are all checked.
- `MapInboundClaims = false` in the API keeps claim names like `scope` and `role` exactly as they appear in the token.
