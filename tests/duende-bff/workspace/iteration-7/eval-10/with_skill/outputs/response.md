# YARP with BFF, configured in code

```
dotnet add package Duende.BFF.Yarp
```

## Program.cs

```csharp
using Duende.Bff;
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
        options.GetClaimsFromUserInfoEndpoint = true;
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access");
    });

builder.Services.AddReverseProxy()
    .AddBffExtensions()          // BFF token management for YARP
    .LoadFromMemory(
        routes:
        [
            new RouteConfig
            {
                RouteId = "api",
                ClusterId = "api-cluster",
                Match = new RouteMatch { Path = "/api/{**catch-all}" }
            }
            .WithAccessToken(TokenType.User)   // YARP uses TokenType (not RequiredTokenType)
            .WithAntiforgeryCheck()
        ],
        clusters:
        [
            new ClusterConfig
            {
                ClusterId = "api-cluster",
                Destinations = new Dictionary<string, DestinationConfig>
                {
                    ["default"] = new() { Address = "https://upstream-api.example.com" }
                }
            }
        ]);

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.MapGet("/", () => "Hello World");

// Anti-forgery is NOT automatic for YARP. Add it to the proxy pipeline.
app.MapReverseProxy(proxyApp =>
{
    proxyApp.UseAntiforgeryCheck();
});

app.Run();
```

## Notes
- `WithAntiforgeryCheck()` marks the route. `proxyApp.UseAntiforgeryCheck()` is what enforces it. Without the middleware, requests aren't checked for `X-CSRF: 1`.
- `TokenType.User` gets the user's access token from the session (refreshing it if needed) and adds it as a bearer token. Anonymous calls are challenged with 401.
- BFF strips the browser's `Cookie` header on YARP routes (`RemoveCookieHeaderFromYarpRequests = true`, since 4.0.4/4.1.3/4.2.1/4.3.1). The upstream API authenticates with the bearer token only.
- SPA calls must send `X-CSRF: 1`.
