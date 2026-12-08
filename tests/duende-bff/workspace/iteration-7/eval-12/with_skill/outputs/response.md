# BFF v4 multi-frontend: `admin` and `portal`

Each frontend gets its own path, its own index.html from the CDN, its own OIDC client and cookie, and its own remote API.

```
dotnet add package Duende.BFF.Yarp
```

## Program.cs

```csharp
using Duende.Bff;
using Duende.Bff.AccessTokenManagement;
using Duende.Bff.DynamicFrontends;
using Duende.Bff.Yarp;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddBff(options =>
    {
        options.IndexHtmlDefaultCacheDuration = TimeSpan.FromMinutes(5);
    })
    // shared defaults for all frontends
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = "https://idp.example.com";
        options.ResponseType = "code";
        options.ResponseMode = "query";
        options.SaveTokens = true;
        options.MapInboundClaims = false;
        options.GetClaimsFromUserInfoEndpoint = true;
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access");
    })
    .ConfigureCookies(o => o.Cookie.SameSite = SameSiteMode.Lax)
    .AddRemoteApis()
    .AddFrontend("admin", frontend =>
    {
        frontend.MatchingPath = "/admin";
        frontend.CdnIndexHtmlUrl = new Uri("https://cdn.example.com/admin/index.html");

        frontend.ConfigureOpenIdConnect(options =>
        {
            options.ClientId = "admin-client";
            options.ClientSecret = builder.Configuration["Frontends:admin:ClientSecret"];
        });

        frontend.AddRemoteApi("admin-api", remote =>
        {
            remote.PathMatch = "/api";                  // → /admin/api/**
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
            options.ClientId = "portal-client";
            options.ClientSecret = builder.Configuration["Frontends:portal:ClientSecret"];
        });

        frontend.AddRemoteApi("portal-api", remote =>
        {
            remote.PathMatch = "/api";                  // → /portal/api/**
            remote.TargetUri = new Uri("https://portal-api.example.com");
            remote.RequiredTokenType = RequiredTokenType.User;
        });
    });

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();      // with AutomaticallyRegisterBffMiddleware = true (default), selection, path mapping,
                   // OIDC callbacks and CDN index.html proxying are wired automatically
app.UseAuthorization();

app.Run();
```

### What you get
- `/admin/bff/login`, `/admin/bff/user`, `/admin/bff/logout` use `admin-client` and an admin-scoped cookie. The `/portal/...` endpoints do the same for `portal-client`.
- `/admin` and its deep links serve the CDN index.html (cached according to `IndexHtmlDefaultCacheDuration`).
- `/admin/api/**` goes to `https://admin-api.example.com` with the admin user's token, and `/portal/api/**` goes to the portal API.
- At the IDP, register the redirect URIs for each client: `https://host/admin/signin-oidc` and `https://host/portal/signin-oidc`, plus their signout callbacks.

### Manual middleware (optional)
If you need finer control, turn off automatic registration:

```csharp
builder.Services.AddBff(o => o.AutomaticallyRegisterBffMiddleware = false) /* ...same... */;

app.UseRouting();
app.UseAuthentication();
app.UseBffPreProcessing();
app.UseBffFrontendSelection();
app.UseBffPathMapping();
app.UseBffOpenIdCallbacks();
app.UseAuthorization();
app.UseBffStaticFileProxying();
```

### Injecting per-frontend config into index.html (optional)

```csharp
public class FrontendConfigTransformer : IIndexHtmlTransformer
{
    public Task<string> TransformAsync(string indexHtml, HttpContext context)
    {
        var script = "<script>window.__CONFIG__ = { api: 'api' };</script>";
        return Task.FromResult(indexHtml.Replace("</head>", script + "</head>"));
    }
}
```

### Anti-forgery
Calls to the frontends' remote APIs **must send `X-CSRF: 1`**. Since 4.0.4, 4.1.3, 4.2.1 and 4.3.1, BFF returns 401 before attaching a token otherwise. There is no per-API opt-out. If you really need one, use the `BffOptions.DisableAntiForgeryCheck` delegate.

Each SPA should use relative paths (`bff/user`, `api/...`) under its own base path, for example `<base href="/admin/">`.
