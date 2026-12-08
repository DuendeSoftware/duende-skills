# BFF behind nginx at `/app`: why the OIDC callback fails

Behind a TLS-terminating proxy, the app sees `http://internal-host/...` with no `/app` prefix. That causes two problems:
1. The `redirect_uri` it builds (`http://host/signin-oidc`) doesn't match the one registered at the IDP, or the callback path doesn't match.
2. Correlation and nonce cookies are issued with the wrong path or without `Secure`. With `SameSite=None`/`Lax` and an HTTP scheme, the browser drops them, so the callback fails with a "correlation failed" error and the user ends up signed out.

## Fix: forwarded headers and a path base

```csharp
using Microsoft.AspNetCore.HttpOverrides;

var builder = WebApplication.CreateBuilder(args);

builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor
                             | ForwardedHeaders.XForwardedProto
                             | ForwardedHeaders.XForwardedHost;
    // Trust only your proxy
    options.KnownProxies.Add(System.Net.IPAddress.Parse("10.0.0.5"));
    // or options.KnownNetworks.Add(...)
});

builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = "https://idp.example.com";
        options.ClientId = "spa-bff-client";
        options.ClientSecret = "secret";
        options.ResponseType = "code";
        options.ResponseMode = "query";
        options.SaveTokens = true;
        options.MapInboundClaims = false;
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access");
    })
    .ConfigureCookies(o => o.Cookie.SameSite = SameSiteMode.Lax); // IDP on another site

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseForwardedHeaders();   // FIRST: restores https scheme and host
app.UsePathBase("/app");     // restores the /app prefix for generated URLs and cookie paths

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.MapGet("/", () => "Hello World");
app.Run();
```

## nginx

```nginx
location /app/ {
    proxy_pass         http://bff_upstream/app/;   # keep the /app prefix (UsePathBase strips it)
    proxy_set_header   Host              $host;
    proxy_set_header   X-Forwarded-Proto $scheme;
    proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
    proxy_set_header   X-Forwarded-Host  $host;
    proxy_buffer_size  128k;      # OIDC headers/cookies can be large
    proxy_buffers      4 256k;
}
```

## Also check
- At the IDP, register the redirect URIs `https://yourhost/app/signin-oidc` and `https://yourhost/app/signout-callback-oidc`.
- The SPA must use `/app/bff/login`, `/app/bff/user` and so on.
- Use `SameSite=Lax`, not `Strict`, when the IDP is on a different site. Otherwise the session cookie isn't sent on the redirect back.
- Multiple instances: use a shared Data Protection key ring, or cookies fail to decrypt on other nodes.
