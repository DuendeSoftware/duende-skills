# Integration testing a protected API with a TestAuthHandler

Replace the JWT bearer scheme with a fake authentication handler in tests. Each test decides which claims the user has by sending request headers, so tests stay independent of each other.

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
    <PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.12.0" />
    <PackageReference Include="xunit" Version="2.9.2" />
    <PackageReference Include="xunit.runner.visualstudio" Version="2.8.2" />
  </ItemGroup>
  <ItemGroup>
    <ProjectReference Include="..\WebApi\WebApi.csproj" />
  </ItemGroup>
</Project>
```

## TestAuthHandler

```csharp
using System.Security.Claims;
using System.Text.Encodings.Web;
using Microsoft.AspNetCore.Authentication;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

public class TestAuthHandler : AuthenticationHandler<AuthenticationSchemeOptions>
{
    public const string SchemeName = "Test";
    public const string UserHeader = "X-Test-User";
    public const string ClaimsHeader = "X-Test-Claims"; // "role=admin;scope=api1"

    public TestAuthHandler(IOptionsMonitor<AuthenticationSchemeOptions> options,
        ILoggerFactory logger, UrlEncoder encoder)
        : base(options, logger, encoder) { }

    protected override Task<AuthenticateResult> HandleAuthenticateAsync()
    {
        // No header = anonymous; the request then gets a 401 challenge
        if (!Request.Headers.TryGetValue(UserHeader, out var user))
            return Task.FromResult(AuthenticateResult.NoResult());

        var claims = new List<Claim> { new("sub", user.ToString()) };

        if (Request.Headers.TryGetValue(ClaimsHeader, out var raw))
        {
            foreach (var pair in raw.ToString().Split(';', StringSplitOptions.RemoveEmptyEntries))
            {
                var parts = pair.Split('=', 2);
                claims.Add(new Claim(parts[0].Trim(), parts[1].Trim()));
            }
        }

        // Use "sub" and "role" as the claim types, the same as the API with MapInboundClaims = false
        var identity = new ClaimsIdentity(claims, SchemeName, "sub", "role");
        var ticket = new AuthenticationTicket(new ClaimsPrincipal(identity), SchemeName);
        return Task.FromResult(AuthenticateResult.Success(ticket));
    }
}
```

## WebApplicationFactory

The policies don't name a scheme, so they use the default scheme. Make "Test" the default authenticate and challenge scheme:

```csharp
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.DependencyInjection;

public class ApiFactory : WebApplicationFactory<Program>
{
    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");
        builder.UseSetting("Authentication:Authority", "https://test.invalid");

        builder.ConfigureTestServices(services =>
        {
            services.AddAuthentication(options =>
                {
                    options.DefaultAuthenticateScheme = TestAuthHandler.SchemeName;
                    options.DefaultChallengeScheme = TestAuthHandler.SchemeName;
                    options.DefaultScheme = TestAuthHandler.SchemeName;
                })
                .AddScheme<AuthenticationSchemeOptions, TestAuthHandler>(TestAuthHandler.SchemeName, _ => { });
        });
    }
}
```

## Helper

```csharp
public static class HttpClientAuthExtensions
{
    public static HttpClient AsUser(this HttpClient client, string sub, params (string Type, string Value)[] claims)
    {
        client.DefaultRequestHeaders.Add(TestAuthHandler.UserHeader, sub);
        if (claims.Length > 0)
            client.DefaultRequestHeaders.Add(TestAuthHandler.ClaimsHeader,
                string.Join(';', claims.Select(c => $"{c.Type}={c.Value}")));
        return client;
    }
}
```

## Tests

```csharp
using System.Net;

public class ProductsEndpointTests : IClassFixture<ApiFactory>
{
    private readonly ApiFactory _factory;
    public ProductsEndpointTests(ApiFactory factory) => _factory = factory;

    [Fact]
    public async Task Unauthenticated_request_returns_401()
    {
        var client = _factory.CreateClient();
        var response = await client.GetAsync("/api/products");
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task User_with_api1_scope_can_list_products()
    {
        var client = _factory.CreateClient().AsUser("alice", ("scope", "api1"));
        var response = await client.GetAsync("/api/products");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    [Fact]
    public async Task User_without_scope_gets_403()
    {
        var client = _factory.CreateClient().AsUser("alice");
        var response = await client.GetAsync("/api/products");
        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task Admin_can_delete_user()
    {
        var client = _factory.CreateClient().AsUser("bob", ("role", "admin"));
        var response = await client.DeleteAsync("/api/admin/users/1");
        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
    }

    [Fact]
    public async Task Non_admin_cannot_access_admin_users()
    {
        var client = _factory.CreateClient().AsUser("carol", ("role", "viewer"), ("scope", "api1"));
        var response = await client.GetAsync("/api/admin/users");
        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }
}
```

## Notes

- Send claims in headers, one client per test. Don't keep the principal in a static field: xUnit runs test classes in parallel, and a shared static would leak between tests.
- Returning `NoResult()` for a request with no header is what produces the **401**. An authenticated user without the required claim gets **403**.
- Keep the claim types the API expects (`role`, `scope`, `sub`), because the API sets `MapInboundClaims = false`.
- The JWT bearer scheme is still registered, but it is never used because "Test" is the default scheme. Its authority is never contacted.
- Register the TestAuthHandler only in the test project, never in production code.
