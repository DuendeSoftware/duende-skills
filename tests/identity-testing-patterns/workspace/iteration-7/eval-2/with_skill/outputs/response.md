# Self-signed JWTs for API tests

To test the API on its own, without a live IdentityServer, the test project issues its own JWTs. They are signed with a **static RSA key** that is created once per test run, and the API's `WebApplicationFactory` is set up to trust **only that key**, with a fixed issuer and the `my-api` audience.

## Packages

```xml
<PackageReference Include="Microsoft.AspNetCore.Mvc.Testing" Version="10.0.0" />
<PackageReference Include="Microsoft.IdentityModel.JsonWebTokens" Version="8.*" />
<PackageReference Include="Microsoft.NET.Test.Sdk" Version="*" />
<PackageReference Include="xunit" Version="*" />
<PackageReference Include="xunit.runner.visualstudio" Version="*" />
```

## TestTokenFactory

```csharp
using System.Security.Claims;
using System.Security.Cryptography;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

public static class TestTokenFactory
{
    public const string Issuer = "https://test-authority";
    public const string DefaultAudience = "my-api";

    // Static key shared by the token factory and the API's validation parameters
    private static readonly RsaSecurityKey TestSigningKey = CreateRsaKey();
    public static SecurityKey SigningKey => TestSigningKey;

    private static RsaSecurityKey CreateRsaKey()
    {
        var rsa = RSA.Create(2048);
        return new RsaSecurityKey(rsa) { KeyId = "test-key-1" };
    }

    public static string CreateAccessToken(
        string subject,
        IEnumerable<Claim> claims,
        string audience = DefaultAudience,
        TimeSpan? lifetime = null)
    {
        var allClaims = new List<Claim>
        {
            new("sub", subject),
            new("jti", Guid.NewGuid().ToString())
        };
        allClaims.AddRange(claims);

        var descriptor = new SecurityTokenDescriptor
        {
            Subject = new ClaimsIdentity(allClaims),
            Issuer = Issuer,
            Audience = audience,
            IssuedAt = DateTime.UtcNow,
            NotBefore = DateTime.UtcNow,
            Expires = DateTime.UtcNow.Add(lifetime ?? TimeSpan.FromMinutes(5)),
            SigningCredentials = new SigningCredentials(TestSigningKey, SecurityAlgorithms.RsaSha256),
            TokenType = "at+jwt" // RFC 9068 access token type
        };

        return new JsonWebTokenHandler().CreateToken(descriptor);
    }
}
```

## API factory that trusts the test key

`Program.cs` sets `Authority`, which would make the API fetch discovery metadata from `https://localhost:5001`. In the test, use `PostConfigure` on the existing `"Bearer"` scheme to clear that and put in the static key:

```csharp
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.IdentityModel.Tokens;

public sealed class ApiFactory : WebApplicationFactory<Program>
{
    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");
        builder.ConfigureTestServices(services =>
        {
            services.PostConfigure<JwtBearerOptions>(JwtBearerDefaults.AuthenticationScheme, options =>
            {
                // No metadata discovery: don't contact a real authority
                options.Authority = null;
                options.MetadataAddress = null!;
                options.Configuration = new Microsoft.IdentityModel.Protocols.OpenIdConnect.OpenIdConnectConfiguration();
                options.ConfigurationManager = null;
                options.RequireHttpsMetadata = false;
                options.MapInboundClaims = false;

                options.TokenValidationParameters = new TokenValidationParameters
                {
                    ValidateIssuerSigningKey = true,
                    IssuerSigningKey = TestTokenFactory.SigningKey,
                    ValidateIssuer = true,
                    ValidIssuer = TestTokenFactory.Issuer,
                    ValidateAudience = true,
                    ValidAudience = "my-api",
                    ValidateLifetime = true,
                    ClockSkew = TimeSpan.Zero,
                    ValidTypes = ["at+jwt"]
                };
            });
        });
    }
}
```

The scheme name `"Bearer"` matches `Program.cs`, so the default scheme and the policies don't change. Only token validation is swapped. Authorization stays fully on.

## Tests

```csharp
using System.Net;
using System.Net.Http.Headers;
using System.Security.Claims;

public class ProductsApiTokenTests : IClassFixture<ApiFactory>
{
    private readonly ApiFactory _factory;
    public ProductsApiTokenTests(ApiFactory factory) => _factory = factory;

    private HttpClient ClientWith(string? token)
    {
        var client = _factory.CreateClient(); // fresh client per test: no header bleed
        if (token is not null)
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);
        return client;
    }

    [Fact]
    public async Task GetProducts_WithValidToken_Returns200()
    {
        var token = TestTokenFactory.CreateAccessToken("user-123",
            [new Claim("scope", "api1")]);

        var response = await ClientWith(token).GetAsync("/api/products");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    [Fact]
    public async Task GetProducts_WithoutToken_Returns401()
    {
        var response = await ClientWith(null).GetAsync("/api/products");
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task WrongAudience_Returns401()
    {
        var token = TestTokenFactory.CreateAccessToken("user-123",
            [new Claim("scope", "api1")], audience: "wrong-api");

        var response = await ClientWith(token).GetAsync("/api/products");
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task ExpiredToken_Returns401()
    {
        var token = TestTokenFactory.CreateAccessToken("user-123",
            [new Claim("scope", "api1")], lifetime: TimeSpan.FromMinutes(-1));

        var response = await ClientWith(token).GetAsync("/api/products");
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task DeleteProduct_AsViewer_Returns403()
    {
        var token = TestTokenFactory.CreateAccessToken("user-123",
            [new Claim("scope", "api1"), new Claim("role", "viewer")]);

        var response = await ClientWith(token).DeleteAsync("/api/products/1");
        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task DeleteProduct_AsAdmin_Returns204()
    {
        var token = TestTokenFactory.CreateAccessToken("admin-1",
            [new Claim("scope", "api1"), new Claim("role", "admin")]);

        var response = await ClientWith(token).DeleteAsync("/api/products/1");
        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
    }
}
```

## Pitfalls

- **Audience:** the token's audience must match `ValidAudience` (`my-api`), or every request returns 401.
- **Claim names:** with `MapInboundClaims = false`, `role` and `scope` keep their short names, which is what your policies check.
- **Keys:** keep the test key in the test project only. Never make production trust it.
- **Scope format:** to emit several scopes, add several `scope` claims, or one space-separated value. Your `RequireClaim("scope", "api1")` policy only matches an exact claim value, so separate claims are the safer choice.
