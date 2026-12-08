# Calling a remote API manually from a local BFF endpoint

Both approaches use `Duende.AccessTokenManagement` (integrated with BFF), which refreshes the access token automatically using the refresh token — so request `offline_access` and set `SaveTokens = true`.

```csharp
using Duende.AccessTokenManagement.OpenIdConnect;
using Duende.Bff;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = "https://idp.example.com";
        options.ClientId = "spa-bff-client";
        options.ClientSecret = "secret";
        options.ResponseType = "code";
        options.ResponseMode = "query";
        options.SaveTokens = true;          // required
        options.MapInboundClaims = false;
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("api");
        options.Scope.Add("offline_access"); // required for refresh
    });

// Option 1: named HttpClient with automatic user token (preferred)
builder.Services.AddUserAccessTokenHttpClient("apiClient", configureClient: client =>
{
    client.BaseAddress = new Uri("https://remote-service/");
});

// (alternative typed client)
// builder.Services.AddHttpClient<RemoteApiClient>(c => c.BaseAddress = new Uri("https://remote-service/"))
//     .AddUserAccessTokenHandler();

builder.Services.AddHttpClient(); // for option 2
builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

// Option 1
app.MapGet("/api/orders", async (IHttpClientFactory factory) =>
{
    var client = factory.CreateClient("apiClient"); // token attached + refreshed automatically
    var response = await client.GetAsync("orders");
    response.EnsureSuccessStatusCode();
    return Results.Text(await response.Content.ReadAsStringAsync(), "application/json");
})
.RequireAuthorization()
.AsBffApiEndpoint();

// Option 2: manual token retrieval
app.MapGet("/api/invoices", async (HttpContext ctx, IHttpClientFactory factory) =>
{
    var token = await ctx.GetUserAccessTokenAsync(); // refreshes if expired
    if (!token.Succeeded) return Results.Unauthorized();   // ATM v4 result type

    var client = factory.CreateClient();
    client.SetBearerToken(token.Token.AccessToken.ToString());
    var response = await client.GetAsync("https://remote-service/invoices");
    return Results.Text(await response.Content.ReadAsStringAsync(), "application/json");
})
.RequireAuthorization()
.AsBffApiEndpoint();

app.Run();
```

(On older ATM versions `GetUserAccessTokenAsync()` returns a `UserToken` with `.AccessToken`/`.IsError`.)

Key points:
- `.AsBffApiEndpoint()` keeps the `X-CSRF` requirement and 401-instead-of-redirect behavior.
- Never return the token to the browser.
