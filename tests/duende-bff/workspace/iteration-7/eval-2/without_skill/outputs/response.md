# Local `/api/orders` and a proxied `/api/catalog`

Add the YARP-based remote API support (the `Duende.BFF.Yarp` package in v4):

```xml
<PackageReference Include="Duende.BFF.Yarp" Version="4.0.0" />
```

```csharp
using Duende.Bff;
using Duende.Bff.Yarp;
using Duende.Bff.AccessTokenManagement;

var builder = WebApplication.CreateBuilder(args);
var oidc = builder.Configuration.GetSection("Oidc");

builder.Services.AddBff()
    .ConfigureOpenIdConnect(o =>
    {
        o.Authority = oidc["Authority"];
        o.ClientId = oidc["ClientId"];
        o.ClientSecret = oidc["ClientSecret"];
        o.ResponseType = "code";
        o.SaveTokens = true;
        o.GetClaimsFromUserInfoEndpoint = true;
        o.MapInboundClaims = false;
        o.Scope.Clear();
        o.Scope.Add("openid");
        o.Scope.Add("profile");
        o.Scope.Add("offline_access");
        o.Scope.Add("catalog");   // API scope for the catalog service
    })
    .AddRemoteApis();

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

// Local API: authenticated, anti-forgery protected
app.MapGet("/api/orders", (HttpContext ctx) =>
    {
        var user = ctx.User.FindFirst("sub")?.Value;
        return Results.Ok(new[]
        {
            new { Id = 1, Product = "Widget", Quantity = 2, User = user },
            new { Id = 2, Product = "Gadget", Quantity = 1, User = user }
        });
    })
    .RequireAuthorization()
    .AsBffApiEndpoint();

// Remote API: /api/catalog/* -> https://catalog-service.internal/api/*
app.MapRemoteBffApiEndpoint("/api/catalog", new Uri("https://catalog-service.internal/api"))
   .WithAccessToken(RequiredTokenType.User);

app.Run();
```

## Notes
- **Anti-forgery:** both endpoints require the `X-CSRF: 1` header from the SPA. `AsBffApiEndpoint()` and remote endpoints apply this automatically.
- **Path mapping:** the path is preserved, so `GET /api/catalog/items/5` goes to `https://catalog-service.internal/api/items/5`.
- **Tokens:** `RequiredTokenType.User` attaches the user's access token and refreshes it if needed. Anonymous calls get a 401.
- **Unauthenticated SPA calls:** BFF returns 401 instead of redirecting.
