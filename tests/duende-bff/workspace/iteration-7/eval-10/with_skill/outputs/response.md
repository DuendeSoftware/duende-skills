# YARP + BFF with in-code configuration

```bash
dotnet add package Duende.BFF.Yarp
```

```csharp
using Duende.Bff;
using Duende.Bff.AccessTokenManagement;
using Duende.Bff.Yarp;
using Yarp.ReverseProxy.Configuration;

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
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access");
    });

builder.Services.AddReverseProxy()
    .AddBffExtensions()
    .LoadFromMemory(
        routes:
        [
            new RouteConfig
            {
                RouteId = "api",
                ClusterId = "api-cluster",
                Match = new RouteMatch { Path = "/api/{**catch-all}" }
            }
            .WithAccessToken(RequiredTokenType.User)
            .WithAntiforgeryCheck()
        ],
        clusters:
        [
            new ClusterConfig
            {
                ClusterId = "api-cluster",
                Destinations = new Dictionary<string, DestinationConfig>
                {
                    ["default"] = new DestinationConfig { Address = "https://upstream-api.example.com" }
                }
            }
        ]);

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.MapReverseProxy(proxyApp =>
{
    proxyApp.UseAntiforgeryCheck(); // required: enforces X-CSRF on routes marked WithAntiforgeryCheck
});

app.Run();
```

Notes:
- `WithAntiforgeryCheck()` marks the route; `UseAntiforgeryCheck()` in the proxy pipeline actually enforces it — omit it and routes are unprotected.
- The BFF strips the browser `Cookie` header from YARP requests (security patch releases); the upstream API authenticates with the bearer token.
- SPA must send `X-CSRF: 1`.
