# User token management: cookie + OIDC + `invoices` client

## Program.cs

```csharp
using Duende.AccessTokenManagement.OpenIdConnect;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(options =>
    {
        options.DefaultScheme = "cookie";
        options.DefaultChallengeScheme = "oidc";
    })
    .AddCookie("cookie", options =>
    {
        options.Cookie.Name = "web";

        // Revoke the refresh token at the authorization server on sign-out
        options.Events.OnSigningOut = async e =>
        {
            await e.HttpContext.RevokeRefreshTokenAsync();
        };
    })
    .AddOpenIdConnect("oidc", options =>
    {
        options.Authority = builder.Configuration["IdentityServer:Authority"]; // https://sts.example.com
        options.ClientId = builder.Configuration["IdentityServer:ClientId"];
        options.ClientSecret = builder.Configuration["IdentityServer:ClientSecret"];
        options.ResponseType = "code";
        options.ResponseMode = "query";

        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("email");
        options.Scope.Add("invoice");
        options.Scope.Add("offline_access"); // required to get a refresh token

        options.GetClaimsFromUserInfoEndpoint = true;
        options.MapInboundClaims = false;

        // REQUIRED: stores the access and refresh tokens in the session
        options.SaveTokens = true;
    });

builder.Services.AddAuthorization();

// Token management services (refresh, storage, revocation)
builder.Services.AddOpenIdConnectAccessTokenManagement();

// Named client that attaches the current user's access token and refreshes it when needed
builder.Services.AddUserAccessTokenHttpClient(
    "invoices",
    configureClient: client =>
    {
        client.BaseAddress = new Uri(builder.Configuration["Apis:InvoiceApi"]!); // https://api.example.com/invoices/
    });

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World");

app.MapGet("/call-api", async (IHttpClientFactory httpClientFactory, CancellationToken ct) =>
{
    var client = httpClientFactory.CreateClient("invoices");
    var response = await client.GetAsync("", ct);
    if (!response.IsSuccessStatusCode)
        return Results.StatusCode((int)response.StatusCode);
    return Results.Ok(await response.Content.ReadAsStringAsync(ct));
}).RequireAuthorization();

app.MapGet("/logout", () => Results.SignOut(
    authenticationSchemes: ["cookie", "oidc"])); // triggers OnSigningOut, which revokes the refresh token

app.Run();
```

## Key points
- Without `SaveTokens = true`, the library has no tokens to use.
- Without `offline_access`, no refresh token is issued. The user must sign in again when the access token expires.
- `RevokeRefreshTokenAsync()` in `OnSigningOut` makes sure the refresh token can't be reused after logout.
- Don't cache tokens yourself. The handler gets and refreshes them for you.
- Keep the client secret out of `appsettings.json` in production. Use user-secrets or Key Vault.
