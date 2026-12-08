# Testing BFF session and antiforgery behaviour

Host the BFF app with a `WebApplicationFactory`, and give the client a **cookie container** and **`AllowAutoRedirect = false`**. Turning off redirects matters because otherwise a redirect to the identity provider can hide the real status code.

Duende BFF behaves like this:

- `/bff/user` returns **401** (not a 302 to login) when there's no session.
- Local API endpoints marked `.AsBffApiEndpoint()` (or `[BffApi]`) return **400** if the `x-csrf: 1` antiforgery header is missing.

The `Program.cs` you showed is a plain JWT API. These tests target your **BFF host**, which has `AddBff()`, cookie plus OIDC authentication, `app.UseBff()`, `app.MapBffManagementEndpoints()`, and a local API such as `app.MapGet("/api/data", ...).RequireAuthorization().AsBffApiEndpoint()`.

## Factory

The factory keeps OIDC from redirecting to a real IdP:

```csharp
using Microsoft.AspNetCore.Authentication.OpenIdConnect;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

public sealed class BffFactory : WebApplicationFactory<Program>
{
    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");
        builder.ConfigureTestServices(services =>
        {
            services.PostConfigure<OpenIdConnectOptions>("oidc", options =>
            {
                // Don't contact a real authority during tests
                options.Events.OnRedirectToIdentityProvider = ctx =>
                {
                    ctx.HandleResponse();
                    return Task.CompletedTask;
                };
            });
        });
    }
}
```

`/bff/user` and the antiforgery check never reach the OIDC handler, but this override stops any test from accidentally redirecting out to a real IdP. If startup fetches OIDC metadata, also set `options.Configuration` to a dummy `OpenIdConnectConfiguration`.

## Tests

```csharp
using System.Net;

public class BffEndpointTests : IClassFixture<BffFactory>
{
    private readonly BffFactory _factory;
    public BffEndpointTests(BffFactory factory) => _factory = factory;

    // A fresh client per test: cookies and default headers don't leak between tests
    private HttpClient CreateClient() =>
        _factory.CreateClient(new WebApplicationFactoryClientOptions
        {
            AllowAutoRedirect = false,
            HandleCookies = true   // cookie container, so a session would be kept if you log in
        });

    [Fact]
    public async Task BffUser_WithoutSession_Returns401()
    {
        var client = CreateClient();

        var request = new HttpRequestMessage(HttpMethod.Get, "/bff/user");
        request.Headers.Add("x-csrf", "1"); // the management endpoints also require the header

        var response = await client.SendAsync(request);

        // 401, not a 302 to the login page
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task LocalApi_WithoutAntiforgeryHeader_Returns400()
    {
        var client = CreateClient();

        var response = await client.GetAsync("/api/data"); // no x-csrf header

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    [Fact]
    public async Task LocalApi_WithAntiforgeryHeader_PassesCsrfCheck()
    {
        var client = CreateClient();

        var request = new HttpRequestMessage(HttpMethod.Get, "/api/data");
        request.Headers.Add("x-csrf", "1");

        var response = await client.SendAsync(request);

        // The header check passes. With no session, authorization now fails with 401, not 400.
        Assert.NotEqual(HttpStatusCode.BadRequest, response.StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }
}
```

The equivalent of `HandleCookies = true` is the explicit form below. `CreateDefaultClient` takes `DelegatingHandler`s, so `WebApplicationFactoryClientOptions` is the easiest way to get both cookies and no auto-redirect.

```csharp
var cookies = new CookieContainer();
var handler = new HttpClientHandler { CookieContainer = cookies, AllowAutoRedirect = false };
```

## Notes

- **Header per request:** add `x-csrf: 1` per request rather than on `DefaultRequestHeaders` of a shared client. Otherwise the "missing header" test can pass or fail depending on which test ran first.
- **401 vs. 302:** `/bff/user` returns 401 when there's no session, so SPAs can detect "not logged in". If you get a 302 instead, check that `MapBffManagementEndpoints()` is mapped and `UseBff()` sits between `UseRouting()`/`UseAuthentication()` and `UseAuthorization()`.
- **Logged-in tests:** to test with a session, sign in a test user through a test-only endpoint that calls `HttpContext.SignInAsync("cookie", principal)`, or a test auth handler. The cookie container then carries the session cookie into `/bff/user`, which should return 200 with the claims, and into `/api/data` with `x-csrf: 1`, which should succeed.
