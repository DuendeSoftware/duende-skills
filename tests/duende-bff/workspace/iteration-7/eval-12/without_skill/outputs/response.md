# BFF v4 multi-frontend setup

BFF v4 supports **multiple frontends** in one host. Each `BffFrontend` has:
- a path to match on
- its own OIDC options and cookie
- an optional remote `index.html` to serve
- its own remote APIs

```csharp
using Duende.Bff;
using Duende.Bff.DynamicFrontends;
using Duende.Bff.Yarp;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddBff()
    // defaults that every frontend shares
    .ConfigureOpenIdConnect(o =>
    {
        o.Authority = "https://idp.example.com";
        o.ResponseType = "code";
        o.ResponseMode = "query";
        o.SaveTokens = true;
        o.GetClaimsFromUserInfoEndpoint = true;
        o.MapInboundClaims = false;
        o.Scope.Clear();
        o.Scope.Add("openid");
        o.Scope.Add("profile");
        o.Scope.Add("offline_access");
    })
    .ConfigureCookies(c => c.Cookie.SameSite = SameSiteMode.Strict)
    .AddRemoteApis()
    .AddFrontends(
        new BffFrontend(BffFrontendName.Parse("admin"))
            .MappedToPath(LocalPath.Parse("/admin"))
            .WithOpenIdConnectOptions(o =>
            {
                o.ClientId = "admin-client";
                o.ClientSecret = builder.Configuration["Admin:ClientSecret"];
                o.Scope.Add("admin-api");
            })
            .WithCdnIndexHtmlUrl(new Uri("https://cdn.example.com/admin/index.html"))
            .WithRemoteApis(
                new RemoteApi(LocalPath.Parse("/api"), new Uri("https://admin-api.example.com"))
                    .WithAccessToken(RequiredTokenType.User)),

        new BffFrontend(BffFrontendName.Parse("portal"))
            .MappedToPath(LocalPath.Parse("/portal"))
            .WithOpenIdConnectOptions(o =>
            {
                o.ClientId = "portal-client";
                o.ClientSecret = builder.Configuration["Portal:ClientSecret"];
                o.Scope.Add("portal-api");
            })
            .WithCdnIndexHtmlUrl(new Uri("https://cdn.example.com/portal/index.html"))
            .WithRemoteApis(
                new RemoteApi(LocalPath.Parse("/api"), new Uri("https://portal-api.example.com"))
                    .WithAccessToken(RequiredTokenType.User))
    );

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.Run();
```

## What you get
- **Admin frontend:** `/admin/bff/login`, `/admin/bff/user`, `/admin/api/*` (proxied to admin-api), and `/admin/*` (serves the admin `index.html` from the CDN).
- **Portal frontend:** the same structure under `/portal`.
- **Cookies:** each frontend gets its own scheme and cookie, so the two sessions are isolated.
- **Redirect URIs:** register each client's redirect URI with the IdP:
  - `https://host/admin/signin-oidc`
  - `https://host/portal/signin-oidc`
- **Loading frontends dynamically:** you can also load frontends from configuration, using `builder.Services.AddBff().LoadConfiguration(builder.Configuration.GetSection("Bff"))`. That supports hot reload.
