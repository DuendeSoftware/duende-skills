# YARP and BFF with in-code configuration

```csharp
using Duende.Bff;
using Duende.Bff.Yarp;
using Duende.Bff.AccessTokenManagement;
using Yarp.ReverseProxy.Configuration;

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
        o.Scope.Add("offline_access");
        o.Scope.Add("api");
    })
    .AddYarpConfig(
        routes: new[]
        {
            new RouteConfig
            {
                RouteId = "api",
                ClusterId = "upstream",
                Match = new RouteMatch { Path = "/api/{**catch-all}" }
            }
            .WithAccessToken(RequiredTokenType.User)   // attach the user's access token
            .WithAntiforgeryCheck()                    // require the X-CSRF header
        },
        clusters: new[]
        {
            new ClusterConfig
            {
                ClusterId = "upstream",
                Destinations = new Dictionary<string, DestinationConfig>
                {
                    ["d1"] = new() { Address = "https://upstream-api.example.com" }
                }
            }
        });

// The equivalent with plain YARP:
// builder.Services.AddReverseProxy()
//     .AddBffExtensions()
//     .LoadFromMemory(routes, clusters);

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.MapReverseProxy(proxyApp =>
{
    proxyApp.UseAntiforgeryCheck();   // enforces X-CSRF on routes marked with WithAntiforgeryCheck
});

app.Run();
```

If your version doesn't have `AddYarpConfig`, register YARP directly:

```csharp
builder.Services.AddReverseProxy()
    .AddBffExtensions()
    .LoadFromMemory(routes, clusters);
```

## Notes
- `WithAccessToken(RequiredTokenType.User)` sets the BFF route metadata (`Duende.Bff.Yarp.TokenType`). The BFF transform then adds `Authorization: Bearer <token>` to the request it forwards.
- `WithAntiforgeryCheck()` marks the route. Requests that don't send `X-CSRF: 1` get a 401 from `UseAntiforgeryCheck()` in the proxy pipeline.
- The YARP routes must be registered after `UseAuthentication`/`UseBff`.
