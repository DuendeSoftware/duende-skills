# Local `/api/orders` + remote `/api/catalog` proxy

Add the YARP-based remote API package: `dotnet add package Duende.BFF.Yarp`.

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
        options.SaveTokens = true;
        options.GetClaimsFromUserInfoEndpoint = true;
        options.MapInboundClaims = false;
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access");
        options.Scope.Add("catalog"); // whatever scope the catalog API needs
    })
    .ConfigureCookies(o => o.Cookie.SameSite = SameSiteMode.Lax)
    .AddRemoteApis();

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

// Local (embedded) API: authenticated + CSRF-protected
app.MapGet("/api/orders", () => Results.Ok(new[]
    {
        new { Id = 1, Product = "Widget", Quantity = 2 },
        new { Id = 2, Product = "Gadget", Quantity = 1 }
    }))
    .RequireAuthorization()
    .AsBffApiEndpoint();

// Remote API: /api/catalog/** -> https://catalog-service.internal/api/**, with user's access token
app.MapRemoteBffApiEndpoint("/api/catalog", new Uri("https://catalog-service.internal/api"))
    .WithAccessToken(RequiredTokenType.User);

app.Run();
```

- `.AsBffApiEndpoint()` enforces the `X-CSRF: 1` header and returns 401/403 instead of redirects.
- `MapRemoteBffApiEndpoint` enforces anti-forgery automatically, forwards all sub-paths, strips the browser Cookie header and attaches/refreshes the user's token (`RequiredTokenType.User` challenges with 401 if not logged in). v3 equivalent was `.RequireAccessToken(TokenType.User)`.
- SPA calls must send `X-CSRF: 1`.
