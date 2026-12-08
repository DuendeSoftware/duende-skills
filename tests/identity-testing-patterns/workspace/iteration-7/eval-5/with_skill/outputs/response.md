# Testing the AdminOnly policy on `DELETE /api/products/{id}`

The `TestAuthHandler` replaces only **authentication**. Your real `AdminOnly` policy (`RequireClaim("role", "admin")`) still runs, so you get 204, 403 or 401 depending on the identity each test sets.

## TestAuthHandler and the claims provider

```csharp
using System.Security.Claims;
using System.Text.Encodings.Web;
using Microsoft.AspNetCore.Authentication;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

public interface ITestClaimsProvider { IEnumerable<Claim>? GetClaims(); }

public sealed class TestClaimsProvider : ITestClaimsProvider
{
    private IEnumerable<Claim>? _claims;
    public void SetClaims(IEnumerable<Claim> claims) => _claims = claims;
    public void ClearClaims() => _claims = null;
    public IEnumerable<Claim>? GetClaims() => _claims;
}

public sealed class TestAuthHandler(
    IOptionsMonitor<AuthenticationSchemeOptions> options,
    ILoggerFactory logger,
    UrlEncoder encoder,
    ITestClaimsProvider claimsProvider)
    : AuthenticationHandler<AuthenticationSchemeOptions>(options, logger, encoder)
{
    public const string SchemeName = "Test";

    protected override Task<AuthenticateResult> HandleAuthenticateAsync()
    {
        var claims = claimsProvider.GetClaims();
        if (claims is null)
            return Task.FromResult(AuthenticateResult.NoResult()); // challenge -> 401

        var identity = new ClaimsIdentity(claims, SchemeName, "name", "role");
        var ticket = new AuthenticationTicket(new ClaimsPrincipal(identity), SchemeName);
        return Task.FromResult(AuthenticateResult.Success(ticket));
    }
}
```

## Factory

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
        builder.ConfigureTestServices(services =>
        {
            services.AddSingleton<ITestClaimsProvider>(ClaimsProvider);
            services.AddAuthentication(o =>
                {
                    // Override the "Bearer" default from Program.cs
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
using System.Security.Claims;

public class DeleteProductAuthorizationTests : IClassFixture<ApiFactory>, IAsyncLifetime
{
    private readonly ApiFactory _factory;
    private readonly HttpClient _client;

    public DeleteProductAuthorizationTests(ApiFactory factory)
    {
        _factory = factory;
        _client = factory.CreateClient();
    }

    // Reset the identity before each test so one test's user can't leak into the next
    public Task InitializeAsync() { _factory.ClaimsProvider.ClearClaims(); return Task.CompletedTask; }
    public Task DisposeAsync() => Task.CompletedTask;

    [Fact]
    public async Task DeleteProduct_AsAdmin_Returns204()
    {
        _factory.ClaimsProvider.SetClaims(
        [
            new Claim("sub", "user-001"),
            new Claim("name", "Alice"),
            new Claim("role", "admin")
        ]);

        var response = await _client.DeleteAsync("/api/products/1");

        Assert.Equal(HttpStatusCode.NoContent, response.StatusCode);
    }

    [Fact]
    public async Task DeleteProduct_AsViewer_Returns403()
    {
        _factory.ClaimsProvider.SetClaims(
        [
            new Claim("sub", "user-002"),
            new Claim("role", "viewer"),   // authenticated, but not an admin
            new Claim("scope", "api1")
        ]);

        var response = await _client.DeleteAsync("/api/products/1");

        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task DeleteProduct_Unauthenticated_Returns401()
    {
        _factory.ClaimsProvider.ClearClaims(); // no identity

        var response = await _client.DeleteAsync("/api/products/1");

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }
}
```

## Why each result happens

| Case | Authentication | Authorization (`AdminOnly`) | Result |
|---|---|---|---|
| `role=admin` | Success | Requirement met | **204 No Content** |
| `role=viewer` | Success | Requirement not met, so **Forbid** | **403** |
| No claims | `NoResult`, so not authenticated | **Challenge** | **401** |

Use the short claim type `"role"`, not `ClaimTypes.Role`. The API sets `MapInboundClaims = false`, and the policy checks the literal `"role"` claim. Don't replace authorization with an "allow all" handler either, because then the 403 case can't be tested.
