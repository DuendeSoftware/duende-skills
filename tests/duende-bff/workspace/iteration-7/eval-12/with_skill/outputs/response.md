# BFF v4 multi-frontend: admin + portal

```csharp
using Duende.Bff;
using Duende.Bff.AccessTokenManagement;
using Duende.Bff.Yarp;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddBff()
    .AddRemoteApis()
    .AddFrontend("admin", frontend =>
    {
        frontend.MatchingPath = "/admin";
        frontend.CdnIndexHtmlUrl = new Uri("https://cdn.example.com/admin/index.html");

        frontend.ConfigureOpenIdConnect(options =>
        {
            options.Authority = "https://idp.example.com";
            options.ClientId = "admin-client";
            options.ClientSecret = "admin-secret";
            options.ResponseType = "code";
            options.ResponseMode = "query";
            options.SaveTokens = true;
            options.Scope.Clear();
            options.Scope.Add("openid");
            options.Scope.Add("profile");
            options.Scope.Add("admin-api");
            options.Scope.Add("offline_access");
        });

        frontend.AddRemoteApi("api", remote =>
        {
            remote.PathMatch = "/api";             // => /admin/api/**
            remote.TargetUri = new Uri("https://admin-api.example.com");
            remote.RequiredTokenType = RequiredTokenType.User;
        });
    })
    .AddFrontend("portal", frontend =>
    {
        frontend.MatchingPath = "/portal";
        frontend.CdnIndexHtmlUrl = new Uri("https://cdn.example.com/portal/index.html");

        frontend.ConfigureOpenIdConnect(options =>
        {
            options.Authority = "https://idp.example.com";
            options.ClientId = "portal-client";
            options.ClientSecret = "portal-secret";
            options.ResponseType = "code";
            options.ResponseMode = "query";
            options.SaveTokens = true;
            options.Scope.Clear();
            options.Scope.Add("openid");
            options.Scope.Add("profile");
            options.Scope.Add("portal-api");
            options.Scope.Add("offline_access");
        });

        frontend.AddRemoteApi("api", remote =>
        {
            remote.PathMatch = "/api";
            remote.TargetUri = new Uri("https://portal-api.example.com");
            remote.RequiredTokenType = RequiredTokenType.User;
        });
    });

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.Run();
```

How it works:
- Requests under `/admin` select the admin frontend; under `/portal` the portal frontend. Each has its own OIDC client and cookie, and its own management endpoints (`/admin/bff/login`, `/portal/bff/user`, …). Register redirect URIs like `https://host/admin/signin-oidc` at the IdP.
- `index.html` is fetched from the CDN and served (cached 5 min by default; tune `IndexHtmlDefaultCacheDuration`). Use an `IIndexHtmlTransformer` to inject runtime config.
- Frontend remote API calls **must send `X-CSRF: 1`** or get 401 (enforced since 4.0.4/4.1.3/4.2.1/4.3.1); there's no per-API `SkipAntiforgery` — use `BffOptions.DisableAntiForgeryCheck` if needed.
- For fine-grained middleware ordering set `AutomaticallyRegisterBffMiddleware = false` and call `UseBffPreProcessing()`, `UseBffFrontendSelection()`, `UseBffPathMapping()`, `UseBffOpenIdCallbacks()`, `UseBffStaticFileProxying()` yourself.
- Frontends can also be loaded from configuration (`Frontends:<name>`).
