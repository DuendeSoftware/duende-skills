# Integration testing the API with a `TestAuthHandler`

The approach is to replace only the **authentication** source with a test scheme that turns a `ClaimsPrincipal` you build in each test into the current user. **Authorization runs as normal**, so your `ApiScope` and `AdminOnly` policies are really enforced, and you can still test 401 and 403. Never disable authorization (for example with an "allow all" handler).

## Test project

```xml
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net10.0</TargetFramework>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
    <IsPackable>false</IsPackable>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.AspNetCore.Mvc.Testing" Version="10.0.0" />
    <PackageReference Include="Microsoft.NET.Test.Sdk" Version="*" />
    <PackageReference Include="xunit" Version="*" />
    <PackageReference Include="xunit.runner.visualstudio" Version="*" />
  </ItemGroup>
  <ItemGroup>
    <ProjectReference Include="..\WebApi\WebApi.csproj" />
  </ItemGroup>
</Project>
```

`public partial class Program { }` is already in `Program.cs`, so `WebApplicationFactory<Program>` works.

## TestAuthHandler and the claims provider

```csharp
using System.Security.Claims;
using System.Text.Encodings.Web;
using Microsoft.AspNetCore.Authentication;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

public interface ITestClaimsProvider
{
    IEnumerable<Claim>? GetClaims();
}

public sealed class TestClaimsProvider : ITestClaimsProvider
{
    private IEnumerable<Claim>? _claims;
    public void SetClaims(IEnumerable<Claim> claims) => _claims = claims;
    public void ClearClaims() => _claims = null;
    public IEnumerable<Claim>? GetClaims() => _claims;
}

public sealed class TestAuthHandler : AuthenticationHandler<AuthenticationSchemeOptions>
{
    public const string SchemeName = "Test";
    private readonly ITestClaimsProvider _claimsProvider;

    public TestAuthHandler(
        IOptionsMonitor<AuthenticationSchemeOptions> options,
        ILoggerFactory logger,
        UrlEncoder encoder,
        ITestClaimsProvider claimsProvider)
        : base(options, logger, encoder)
        => _claimsProvider = claimsProvider;

    protected override Task<AuthenticateResult> HandleAuthenticateAsync()
    {
        var claims = _claimsProvider.GetClaims();
        if (claims is null)
            return Task.FromResult(AuthenticateResult.NoResult()); // -> challenge -> 401

        var identity = new ClaimsIdentity(claims, SchemeName, "name", "role");
        var principal = new ClaimsPrincipal(identity);
        var ticket = new AuthenticationTicket(principal, SchemeName);
        return Task.FromResult(AuthenticateResult.Success(ticket));
    }
}
```

`NoResult()` means "not authenticated". The authorization middleware then challenges the default scheme, and the handler's default challenge returns **401**. A user who is authenticated but lacks the right claim gets **403**.

## WebApplicationFactory

Your API registers `"Bearer"` as the default scheme, and the policies don't name a scheme, so the default scheme is what gets used. Make `Test` the default authenticate and challenge scheme:

```csharp
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

public sealed class ApiFactory : WebApplicationFactory<Program>
{
    public TestClaimsProvider ClaimsProvider { get; } = new();

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");
        builder.ConfigureTestServices(services =>
        {
            services.AddSingleton<ITestClaimsProvider>(ClaimsProvider);

            services.AddAuthentication(options =>
                {
                    options.DefaultScheme = TestAuthHandler.SchemeName;
                    options.DefaultAuthenticateScheme = TestAuthHandler.SchemeName;
                    options.DefaultChallengeScheme = TestAuthHandler.SchemeName;
                })
                .AddScheme<AuthenticationSchemeOptions, TestAuthHandler>(
                    TestAuthHandler.SchemeName, _ => { });
        });
    }
}
```

The JWT Bearer handler stays registered but is never used, so no request goes to `https://localhost:5001`.

## Tests

```csharp
using System.Net;
using System.Security.Claims;

public class ProductsApiTests : IClassFixture<ApiFactory>, IAsyncLifetime
{
    private readonly ApiFactory _factory;
    private readonly HttpClient _client;

    public ProductsApiTests(ApiFactory factory)
    {
        _factory = factory;
        _client = factory.CreateClient();
    }

    // Reset identity before each test so state doesn't bleed between tests
    public Task InitializeAsync() { _factory.ClaimsProvider.ClearClaims(); return Task.CompletedTask; }
    public Task DisposeAsync() => Task.CompletedTask;

    [Fact]
    public async Task GetProducts_WithApiScope_Returns200()
    {
        _factory.ClaimsProvider.SetClaims(
        [
            new Claim("sub", "user-001"),
            new Claim("scope", "api1")
        ]);

        var response = await _client.GetAsync("/api/products");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    [Theory]
    [InlineData("GET", "/api/products")]
    [InlineData("GET", "/api/products/1")]
    [InlineData("DELETE", "/api/products/1")]
    [InlineData("GET", "/api/admin/users")]
    [InlineData("DELETE", "/api/admin/users/1")]
    public async Task Unauthenticated_Returns401(string method, string url)
    {
        _factory.ClaimsProvider.ClearClaims();

        var response = await _client.SendAsync(new HttpRequestMessage(new HttpMethod(method), url));
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task GetProducts_WithoutScope_Returns403()
    {
        _factory.ClaimsProvider.SetClaims([new Claim("sub", "user-001")]);

        var response = await _client.GetAsync("/api/products");
        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task AdminUsers_AsAdmin_Returns200()
    {
        _factory.ClaimsProvider.SetClaims(
        [
            new Claim("sub", "user-001"),
            new Claim("role", "admin")
        ]);

        var response = await _client.GetAsync("/api/admin/users");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    [Fact]
    public async Task AdminUsers_AsViewer_Returns403()
    {
        _factory.ClaimsProvider.SetClaims(
        [
            new Claim("sub", "user-002"),
            new Claim("role", "viewer"),
            new Claim("scope", "api1")
        ]);

        var response = await _client.DeleteAsync("/api/admin/users/42");
        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }
}
```

## Notes

- **Claim types:** your API sets `MapInboundClaims = false`, and the policies check the raw `"role"` and `"scope"` claim types. Use those exact short names in tests, not `ClaimTypes.Role`.
- **Shared state:** the claims provider is a singleton on the class fixture. xUnit runs the tests in one class one after another, and `InitializeAsync` resets the provider before each test. Don't share one factory across test classes that run in parallel. If you need that, use a fresh factory per class, or send the identity in a request header.
- **Real token checks:** to also test token validation (audience, issuer, signature), add tests that use self-signed JWTs, or an in-process IdentityServer.
