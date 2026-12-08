# User token client + client credentials client in one web app

```csharp
using Duende.AccessTokenManagement;
using Duende.AccessTokenManagement.OpenIdConnect;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(options =>
    {
        options.DefaultScheme = "cookie";
        options.DefaultChallengeScheme = "oidc";
    })
    .AddCookie("cookie", options =>
    {
        options.Events.OnSigningOut = async e => await e.HttpContext.RevokeRefreshTokenAsync();
    })
    .AddOpenIdConnect("oidc", options =>
    {
        options.Authority = builder.Configuration["IdentityServer:Authority"];
        options.ClientId = builder.Configuration["IdentityServer:ClientId"];
        options.ClientSecret = builder.Configuration["IdentityServer:ClientSecret"];
        options.ResponseType = "code";
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("invoice");
        options.Scope.Add("offline_access");
        options.MapInboundClaims = false;
        options.SaveTokens = true; // required
    });
builder.Services.AddAuthorization();

// Also registers client credentials support that uses the OIDC client's credentials
builder.Services.AddOpenIdConnectAccessTokenManagement(options =>
{
    options.ClientCredentialsScope = "masterdata"; // scope for the M2M token
});

// 1) Invoice API: uses the logged-in user's access token
builder.Services.AddUserAccessTokenHttpClient(
    "invoices",
    configureClient: client => client.BaseAddress = new Uri("https://api.example.com/invoices/"));

// 2) Master data API: uses a client credentials token (no user involved)
builder.Services.AddClientAccessTokenHttpClient(
    "masterdata",
    configureClient: client => client.BaseAddress = new Uri("https://api.example.com/masterdata/"));

var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/call-api", async (IHttpClientFactory httpClientFactory, CancellationToken ct) =>
{
    var invoices = await httpClientFactory.CreateClient("invoices").GetStringAsync("", ct);
    var masterData = await httpClientFactory.CreateClient("masterdata").GetStringAsync("", ct);
    return Results.Ok(new { invoices, masterData });
}).RequireAuthorization();

app.Run();
```

For typed clients, use `.AddUserAccessTokenHandler()` and `.AddClientAccessTokenHandler()` on `AddHttpClient<T>()`.

### Alternative: a separate client credentials client
If the master data API needs a different client ID or secret, define it explicitly:

```csharp
builder.Services.AddClientCredentialsTokenManagement()
    .AddClient(ClientCredentialsClientName.Parse("masterdata.client"), c =>
    {
        c.TokenEndpoint = new Uri("https://sts.example.com/connect/token");
        c.ClientId = ClientId.Parse("webapp-m2m");
        c.ClientSecret = ClientSecret.Parse("...");
        c.Scope = Scope.Parse("masterdata");
    });

builder.Services.AddClientCredentialsHttpClient("masterdata",
    ClientCredentialsClientName.Parse("masterdata.client"),
    c => c.BaseAddress = new Uri("https://api.example.com/masterdata/"));
```

Notes:
- `SaveTokens = true` and `offline_access` are required for user tokens.
- Revoke the refresh token on sign-out.
- Don't cache tokens yourself.
