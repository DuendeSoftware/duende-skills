# Calling a remote API from a local BFF endpoint with the user's token

Both approaches rely on Duende.AccessTokenManagement, which BFF wires up for you. It reads the token from the session and refreshes it with the refresh token when it has expired. That requires `SaveTokens = true` and the `offline_access` scope.

```csharp
using Duende.AccessTokenManagement.OpenIdConnect;
using Duende.Bff;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = builder.Configuration["Oidc:Authority"];
        options.ClientId = builder.Configuration["Oidc:ClientId"];
        options.ClientSecret = builder.Configuration["Oidc:ClientSecret"];
        options.ResponseType = "code";
        options.ResponseMode = "query";
        options.SaveTokens = true;
        options.MapInboundClaims = false;
        options.GetClaimsFromUserInfoEndpoint = true;
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access");
        options.Scope.Add("api");
    });

// Pattern A: named HttpClient, token attached and refreshed automatically
builder.Services.AddUserAccessTokenHttpClient("remoteApi", configureClient: client =>
{
    client.BaseAddress = new Uri("https://remote-service.example.com/");
});

// (alternative: typed client)
// builder.Services.AddHttpClient<RemoteApiClient>(c => c.BaseAddress = new Uri("https://remote-service.example.com/"))
//     .AddUserAccessTokenHandler();

builder.Services.AddHttpClient(); // plain factory for Pattern B
builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

// Pattern A (preferred)
app.MapGet("/api/data", async (IHttpClientFactory factory, CancellationToken ct) =>
{
    var client = factory.CreateClient("remoteApi");
    var response = await client.GetAsync("data", ct);
    return Results.Content(await response.Content.ReadAsStringAsync(ct),
        "application/json", statusCode: (int)response.StatusCode);
})
.RequireAuthorization()
.AsBffApiEndpoint();

// Pattern B: get the token manually
app.MapGet("/api/data-manual", async (HttpContext ctx, IHttpClientFactory factory, CancellationToken ct) =>
{
    var token = await ctx.GetUserAccessTokenAsync(cancellationToken: ct); // refreshes if expired
    if (!token.Succeeded)   // ATM v4 result type; refresh failed → force re-login
        return Results.Unauthorized();

    var client = factory.CreateClient();
    client.SetBearerToken(token.Token.AccessToken.ToString());

    var response = await client.GetAsync("https://remote-service.example.com/data", ct);
    return Results.Content(await response.Content.ReadAsStringAsync(ct),
        "application/json", statusCode: (int)response.StatusCode);
})
.RequireAuthorization()
.AsBffApiEndpoint();

app.Run();
```

Notes:
- `.AsBffApiEndpoint()` enforces `X-CSRF: 1` and turns challenges into 401 responses. Keep it on.
- On older ATM versions, `GetUserAccessTokenAsync()` returns a `UserToken` with `.AccessToken` and `.IsError`. Adjust the check to match your version.
- Never return the token to the browser, for example with `Results.Json(new { token })`. That defeats the purpose of BFF.
- Prefer Pattern A. Token handling stays in the pipeline, and on a 401 the handler retries once with a refreshed token.
