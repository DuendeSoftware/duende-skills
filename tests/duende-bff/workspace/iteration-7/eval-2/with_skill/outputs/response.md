# Local API plus a remote catalog proxy (BFF v4)

Add the YARP-based remote API package:

```
dotnet add package Duende.BFF.Yarp
```

## Program.cs

```csharp
using Duende.Bff;
using Duende.Bff.AccessTokenManagement;
using Duende.Bff.Yarp;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = builder.Configuration["Oidc:Authority"];
        options.ClientId = builder.Configuration["Oidc:ClientId"];
        options.ClientSecret = builder.Configuration["Oidc:ClientSecret"];
        options.ResponseType = "code";
        options.ResponseMode = "query";
        options.GetClaimsFromUserInfoEndpoint = true;
        options.SaveTokens = true;
        options.MapInboundClaims = false;
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access");
        // options.Scope.Add("catalog"); // the API scope the catalog service expects
    })
    .ConfigureCookies(o => o.Cookie.SameSite = SameSiteMode.Lax)
    .AddRemoteApis();

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

// Local (embedded) API: authenticated, with X-CSRF enforced
app.MapGet("/api/orders", (HttpContext ctx) =>
{
    var orders = new[]
    {
        new { Id = 1, Product = "Widget", Quantity = 2 },
        new { Id = 2, Product = "Gadget", Quantity = 1 }
    };
    return Results.Ok(orders);
})
.RequireAuthorization()
.AsBffApiEndpoint();

// Remote API: /api/catalog/** → https://catalog-service.internal/api/**
app.MapRemoteBffApiEndpoint("/api/catalog", new Uri("https://catalog-service.internal/api"))
    .WithAccessToken(RequiredTokenType.User);

app.Run();
```

## How it works
- `.AsBffApiEndpoint()` requires the `X-CSRF: 1` header and returns 401/403 instead of redirecting. Without it, the endpoint is open to CSRF.
- `MapRemoteBffApiEndpoint` enforces anti-forgery automatically. It also takes the user's access token from the session (refreshing it if needed), sends it as `Authorization: Bearer`, and strips the browser's `Cookie` header.
- `RequiredTokenType.User` challenges (returns 401) when the user is anonymous.
- The mapping covers the whole sub-path, so `/api/catalog/items/5` goes to `https://catalog-service.internal/api/items/5`. Keep the prefix narrow.

From the SPA, send the header on every call:

```javascript
fetch('/api/catalog/items', { headers: { 'X-CSRF': '1' } });
```
