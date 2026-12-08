# Calling a remote API from a local BFF endpoint

BFF builds on **Duende.AccessTokenManagement**, which BFF v4 registers for you. That gives you two options:

1. **A named `HttpClient`** with `AddUserAccessTokenHandler()`. The handler attaches the current user's token, refreshing it if needed, and retries once on a 401.
2. **`HttpContext.GetUserAccessTokenAsync()`** for full manual control.

```csharp
using Duende.AccessTokenManagement.OpenIdConnect;
using Duende.Bff;
using System.Net.Http.Headers;

var builder = WebApplication.CreateBuilder(args);
var oidc = builder.Configuration.GetSection("Oidc");

builder.Services.AddBff()
    .ConfigureOpenIdConnect(o =>
    {
        o.Authority = oidc["Authority"];
        o.ClientId = oidc["ClientId"];
        o.ClientSecret = oidc["ClientSecret"];
        o.ResponseType = "code";
        o.SaveTokens = true;                 // required: tokens stored in the session
        o.GetClaimsFromUserInfoEndpoint = true;
        o.MapInboundClaims = false;
        o.Scope.Clear();
        o.Scope.Add("openid");
        o.Scope.Add("profile");
        o.Scope.Add("offline_access");       // required for automatic refresh
        o.Scope.Add("api");
    });

// Option 1: named HttpClient with automatic user token handling
builder.Services.AddHttpClient("remote-api", c =>
    {
        c.BaseAddress = new Uri("https://api.example.com/");
    })
    .AddUserAccessTokenHandler();

// Option 2: plain client for manual token attachment
builder.Services.AddHttpClient("remote-api-manual", c =>
    c.BaseAddress = new Uri("https://api.example.com/"));

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

// Option 1: named HttpClient
app.MapGet("/api/orders", async (IHttpClientFactory factory, CancellationToken ct) =>
    {
        var client = factory.CreateClient("remote-api");
        var response = await client.GetAsync("orders", ct);
        if (!response.IsSuccessStatusCode)
            return Results.StatusCode((int)response.StatusCode);

        return Results.Content(await response.Content.ReadAsStringAsync(ct), "application/json");
    })
    .RequireAuthorization()
    .AsBffApiEndpoint();

// Option 2: manual GetUserAccessTokenAsync
app.MapGet("/api/profile", async (HttpContext ctx, IHttpClientFactory factory, CancellationToken ct) =>
    {
        var tokenResult = await ctx.GetUserAccessTokenAsync(ct: ct);   // refreshes if expired

        if (!tokenResult.WasSuccessful(out var token, out var failure))
        {
            // refresh failed (e.g. refresh token expired/revoked): tell the SPA to re-login
            return Results.Unauthorized();
        }

        var client = factory.CreateClient("remote-api-manual");
        using var request = new HttpRequestMessage(HttpMethod.Get, "profile");
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token.AccessToken.ToString());

        var response = await client.SendAsync(request, ct);
        if (!response.IsSuccessStatusCode)
            return Results.StatusCode((int)response.StatusCode);

        return Results.Content(await response.Content.ReadAsStringAsync(ct), "application/json");
    })
    .RequireAuthorization()
    .AsBffApiEndpoint();

app.Run();
```

## Notes
- **AccessTokenManagement v3 vs v2:** in v3 (used by BFF v4), `GetUserAccessTokenAsync` returns a `TokenResult<UserToken>` that you check with `WasSuccessful`. In older versions you checked `token.IsError` / `token.AccessToken` instead.
- **Typed clients:** `.AddUserAccessTokenHandler()` works on typed clients as well.
- **Per-request parameters:** pass `UserTokenRequestParameters`, for example to request a resource-specific token or force a renewal (`ForceTokenRenewal`).
- **Anti-forgery:** both endpoints are `AsBffApiEndpoint()`, so the SPA must send `X-CSRF: 1`.
- **Calls without a user:** for machine-to-machine calls, use `AddClientAccessTokenHandler()` / `GetClientAccessTokenAsync()`.
