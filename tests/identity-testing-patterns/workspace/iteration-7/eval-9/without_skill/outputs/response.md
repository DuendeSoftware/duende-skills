# Testing Duende BFF endpoints: /bff/user and the antiforgery header

Duende BFF protects its management endpoints and local APIs (`.AsBffApiEndpoint()` / `[BffApi]`) by requiring the `X-CSRF: 1` header. If the header is missing, BFF returns **401**. A local API endpoint that is called without it is rejected. (Some versions and settings return 400 instead; assert on what your version actually returns.) A `/bff/user` call with the header but no session returns **401**, because BFF turns the challenge into a status code instead of a redirect.

## BFF host (for reference)

```csharp
builder.Services.AddBff();
builder.Services.AddAuthentication(o =>
    {
        o.DefaultScheme = "cookie";
        o.DefaultChallengeScheme = "oidc";
        o.DefaultSignOutScheme = "oidc";
    })
    .AddCookie("cookie")
    .AddOpenIdConnect("oidc", o => { /* authority, client id, ... */ });

var app = builder.Build();
app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();
app.MapBffManagementEndpoints();
app.MapGet("/api/data", () => Results.Ok(new { value = 42 }))
   .RequireAuthorization()
   .AsBffApiEndpoint();
app.Run();

public partial class Program { }
```

## Factory

The tests never reach the OIDC provider. Give the OIDC handler fake settings so it doesn't fail on startup:

```csharp
using Microsoft.AspNetCore.Authentication.OpenIdConnect;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;

public class BffFactory : WebApplicationFactory<Program>
{
    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");
        builder.ConfigureTestServices(services =>
        {
            services.PostConfigure<OpenIdConnectOptions>("oidc", o =>
            {
                o.Authority = "https://idp.test";
                o.Configuration = new Microsoft.IdentityModel.Protocols.OpenIdConnect.OpenIdConnectConfiguration
                {
                    AuthorizationEndpoint = "https://idp.test/connect/authorize",
                    TokenEndpoint = "https://idp.test/connect/token",
                    EndSessionEndpoint = "https://idp.test/connect/endsession"
                };
            });
        });
    }

    public HttpClient CreateBffClient() => CreateClient(new WebApplicationFactoryClientOptions
    {
        AllowAutoRedirect = false,   // we want to see the raw status codes
        HandleCookies = true
    });
}
```

## Tests

```csharp
using System.Net;

public class BffSecurityTests(BffFactory factory) : IClassFixture<BffFactory>
{
    private static HttpRequestMessage Get(string url, bool csrf)
    {
        var req = new HttpRequestMessage(HttpMethod.Get, url);
        if (csrf) req.Headers.Add("X-CSRF", "1");
        return req;
    }

    [Fact]
    public async Task BffUser_without_session_returns_401()
    {
        var client = factory.CreateBffClient();
        var response = await client.SendAsync(Get("/bff/user", csrf: true));

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
        Assert.Null(response.Headers.Location); // no redirect to the IdP
    }

    [Fact]
    public async Task BffUser_without_session_and_slide_disabled_returns_401()
    {
        var client = factory.CreateBffClient();
        var response = await client.SendAsync(Get("/bff/user?slide=false", csrf: true));
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task Local_api_without_antiforgery_header_is_rejected()
    {
        var client = factory.CreateBffClient();
        var response = await client.SendAsync(Get("/api/data", csrf: false));

        // Duende BFF rejects requests that lack X-CSRF. Adjust to the status code your BFF version uses.
        Assert.True(response.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.Unauthorized,
            $"Unexpected {response.StatusCode}");
    }

    [Fact]
    public async Task Local_api_with_header_but_no_session_returns_401()
    {
        var client = factory.CreateBffClient();
        var response = await client.SendAsync(Get("/api/data", csrf: true));
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }
}
```

If you want an exact `400` for a missing header, make that explicit and test for it. One way is a small middleware or endpoint filter that checks `X-CSRF` and returns `Results.BadRequest()`. Another is to check what `BffOptions` and your BFF version return for an antiforgery failure, then assert that exact code.

## Testing with an authenticated session

To test the positive paths (200 from `/bff/user` with claims, 200 from `/api/data`), sign in a cookie without the IdP. One way is a test-only endpoint:

```csharp
// in the factory's ConfigureTestServices, register a startup filter that maps:
app.MapGet("/test/login", async (HttpContext ctx) =>
{
    var principal = new ClaimsPrincipal(new ClaimsIdentity(
        new[] { new Claim("sub", "alice"), new Claim("name", "Alice") }, "cookie", "name", "role"));
    await ctx.SignInAsync("cookie", principal);
});
```

Call `/test/login` first with a client that keeps cookies, then call `/bff/user` with `X-CSRF: 1` and expect 200 with a JSON array of `{ type, value }` claims, including `bff:logout_url`. Another way is to run an in-process IdentityServer and do the full OIDC flow with cookie-aware `HttpClient`s.
