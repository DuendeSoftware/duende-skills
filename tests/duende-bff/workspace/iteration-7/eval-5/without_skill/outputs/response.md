# BFF behind nginx at a `/app` sub-path

The OIDC callback fails because the BFF doesn't know its **public** URL. TLS ends at nginx, so the app sees `http://internal-host/signin-oidc`. The consequences:

- **Wrong redirect URI:** `redirect_uri` is built with the wrong scheme, host or path, so the IdP rejects it or sends the user back to the wrong place.
- **Cookies don't stick:** the correlation and nonce cookies are written with `Secure`/`SameSite=None` (and the `__Host-` session cookie needs HTTPS), so over what the app thinks is http they're dropped or scoped to the wrong path. The callback then fails with "Correlation failed", or the session cookie never sticks, and the user looks logged out.
- **Missing path base:** without `/app`, the callback `/signin-oidc` isn't routed to the app, and the cookie path is wrong.

## Fix: forwarded headers plus a path base

```csharp
using Microsoft.AspNetCore.HttpOverrides;

var builder = WebApplication.CreateBuilder(args);

builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedFor
                       | ForwardedHeaders.XForwardedProto
                       | ForwardedHeaders.XForwardedHost;
    // trust nginx: either list it, or clear (only if the app is not reachable directly)
    o.KnownIPNetworks.Clear();   // KnownNetworks on older versions
    o.KnownProxies.Clear();
});

builder.Services.AddBff()
    .ConfigureOpenIdConnect(o =>
    {
        o.Authority = "https://idp.example.com";
        o.ClientId = "spa-bff-client";
        o.ClientSecret = "secret";
        o.ResponseType = "code";
        o.SaveTokens = true;
        o.Scope.Add("offline_access");
        // CallbackPath stays "/signin-oidc"; PathBase makes it /app/signin-oidc
    });

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseForwardedHeaders();     // FIRST
app.UsePathBase("/app");       // so redirect_uri = https://public-host/app/signin-oidc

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
    proxy_pass         http://bff_upstream;   # no trailing slash: keep /app in the path
    proxy_set_header   Host              $host;
    proxy_set_header   X-Forwarded-Proto $scheme;
    proxy_set_header   X-Forwarded-Host  $host;
    proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
    proxy_buffer_size        128k;   # large OIDC headers/cookies
    proxy_buffers            4 256k;
    proxy_busy_buffers_size  256k;
}
```

If nginx strips `/app` (`proxy_pass http://upstream/;`), send `X-Forwarded-Prefix /app` instead. Then set the path base from that header in middleware, or add `ForwardedHeaders.XForwardedPrefix` (.NET 8+).

## Also check
- **IdP redirect URIs:** register `https://public-host/app/signin-oidc` and `https://public-host/app/signout-callback-oidc` with the IdP.
- **Cookie name:** a `__Host-` cookie needs `Path=/`. With a sub-path, the cookie path becomes `/app`, so rename the cookie (for example `__Secure-bff`) or set `Cookie.Path = "/"`.
- **nginx buffers:** if nginx returns 502 on the callback, the buffers are too small for the large `Set-Cookie` headers. Use the buffer sizes above, or turn on server-side sessions to keep cookies small.
- **SPA URLs:** the SPA must call `/app/bff/login`, `/app/bff/user` and `/app/api/...`.
