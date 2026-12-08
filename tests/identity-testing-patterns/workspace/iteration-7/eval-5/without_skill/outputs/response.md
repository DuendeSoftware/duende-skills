# Testing the AdminOnly policy on DELETE /api/products/{id}

## TestAuthHandler (claims taken from request headers)

```csharp
using System.Security.Claims;
using System.Text.Encodings.Web;
using Microsoft.AspNetCore.Authentication;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

public class TestAuthHandler(IOptionsMonitor<AuthenticationSchemeOptions> options, ILoggerFactory logger, UrlEncoder encoder)
    : AuthenticationHandler<AuthenticationSchemeOptions>(options, logger, encoder)
{
    public const string SchemeName = "Test";
    public const string RolesHeader = "X-Test-Roles";

    protected override Task<AuthenticateResult> HandleAuthenticateAsync()
    {
        if (!Request.Headers.TryGetValue(RolesHeader, out var roles))
            return Task.FromResult(AuthenticateResult.NoResult()); // anonymous -> 401

        var claims = new List<Claim> { new("sub", "test-user") };
        claims.AddRange(roles.ToString()
            .Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Select(r => new Claim("role", r)));

        var identity = new ClaimsIdentity(claims, SchemeName, "sub", "role");
        return Task.FromResult(AuthenticateResult.Success(
            new AuthenticationTicket(new ClaimsPrincipal(identity), SchemeName)));
    }
}
```

## Factory

```csharp
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;

public class ApiFactory : WebApplicationFactory<Program>
{
    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.ConfigureTestServices(services =>
        {
            services.AddAuthentication(o =>
                {
                    o.DefaultScheme = TestAuthHandler.SchemeName;
                    o.DefaultAuthenticateScheme = TestAuthHandler.SchemeName;
                    o.DefaultChallengeScheme = TestAuthHandler.SchemeName;
                })
                .AddScheme<AuthenticationSchemeOptions, TestAuthHandler>(TestAuthHandler.SchemeName, _ => { });
        });
    }
}
```

## Tests

```csharp
using System.Net;

public class DeleteProductAuthorizationTests(ApiFactory factory) : IClassFixture<ApiFactory>
{
    private async Task<HttpResponseMessage> DeleteAs(string? role)
    {
        var client = factory.CreateClient();
        var request = new HttpRequestMessage(HttpMethod.Delete, "/api/products/1");
        if (role is not null)
            request.Headers.Add(TestAuthHandler.RolesHeader, role);
        return await client.SendAsync(request);
    }

    [Fact]
    public async Task Admin_role_returns_204_NoContent()
    {
        var response = await DeleteAs("admin");
        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
    }

    [Fact]
    public async Task Viewer_role_returns_403_Forbidden()
    {
        var response = await DeleteAs("viewer");
        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task No_authentication_returns_401_Unauthorized()
    {
        var response = await DeleteAs(null);
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }
}
```

## Why each result happens

| Scenario | Authentication | `AdminOnly` (`role` = `admin`) | Result |
|---|---|---|---|
| admin | success | satisfied | 204 |
| viewer | success | not satisfied → Forbid | 403 |
| no header | `NoResult` → Challenge | — | 401 |

- The claim type must be exactly `role`, not `ClaimTypes.Role`. With `MapInboundClaims = false`, the policy looks for the literal `role` claim.
- Each request carries its own header, so tests running in parallel don't share state.
- You could also add a `[Theory]` over the `/api/admin/users` endpoints to check that every AdminOnly route is protected the same way.
