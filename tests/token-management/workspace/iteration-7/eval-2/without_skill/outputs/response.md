# User token management with cookie + OIDC

```csharp
using Duende.AccessTokenManagement.OpenIdConnect;
using Microsoft.AspNetCore.Authentication;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(options =>
    {
        options.DefaultScheme = "cookie";
        options.DefaultChallengeScheme = "oidc";
        options.DefaultSignOutScheme = "oidc";
    })
    .AddCookie("cookie", options =>
    {
        options.ExpireTimeSpan = TimeSpan.FromHours(8);
        options.SlidingExpiration = false;
    })
    .AddOpenIdConnect("oidc", options =>
    {
        options.Authority = builder.Configuration["IdentityServer:Authority"]; // https://sts.example.com
        options.ClientId = builder.Configuration["IdentityServer:ClientId"];
        options.ClientSecret = builder.Configuration["IdentityServer:ClientSecret"];
        options.ResponseType = "code";
        options.UsePkce = true;
        options.Scope.Clear();
        foreach (var s in "openid profile email invoice offline_access".Split(' '))
            options.Scope.Add(s);
        options.SaveTokens = true;               // required: tokens stored in the cookie
        options.GetClaimsFromUserInfoEndpoint = true;
        options.MapInboundClaims = false;
    });

builder.Services.AddAuthorization();

builder.Services.AddOpenIdConnectAccessTokenManagement(options =>
{
    options.RefreshBeforeExpiration = TimeSpan.FromSeconds(60);
});

builder.Services.AddHttpClient("invoices", c =>
    {
        c.BaseAddress = new Uri(builder.Configuration["Apis:InvoiceApi"]!);
    })
    .AddUserAccessTokenHandler();

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World");

app.MapGet("/call-api", async (IHttpClientFactory httpClientFactory, CancellationToken ct) =>
{
    var client = httpClientFactory.CreateClient("invoices");
    var json = await client.GetStringAsync("", ct);
    return Results.Ok(json);
}).RequireAuthorization();

app.MapGet("/logout", async (HttpContext ctx) =>
{
    // Revoke the refresh token at the STS before signing out
    await ctx.RevokeRefreshTokenAsync();
    await ctx.SignOutAsync("cookie");
    await ctx.SignOutAsync("oidc");
}).RequireAuthorization();

app.Run();
```

Key points:
- `SaveTokens = true` and `offline_access` are needed for refresh.
- `AddUserAccessTokenHandler()` attaches the token and refreshes it automatically.
- `RevokeRefreshTokenAsync()` (extension on `HttpContext` from `Duende.AccessTokenManagement.OpenIdConnect`) revokes the refresh token on sign-out, so it can't be reused after logout.
