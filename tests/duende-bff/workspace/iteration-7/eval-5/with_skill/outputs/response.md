# BFF behind nginx at `/app`: fixing the OIDC callback

Behind a TLS-terminating proxy at a sub-path, the BFF thinks it runs on `http://host/` — so the generated `redirect_uri` (`/signin-oidc`) has the wrong scheme/path, the callback doesn't hit the app (or the correlation/nonce cookies with path `/app` aren't matched), and the Secure cookie isn't issued. You need forwarded headers + path base.

```csharp
using Microsoft.AspNetCore.HttpOverrides;

var builder = WebApplication.CreateBuilder(args);

builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor
                             | ForwardedHeaders.XForwardedProto
                             | ForwardedHeaders.XForwardedHost;
    // trust your nginx (or clear the defaults if you know the network)
    options.KnownProxies.Add(System.Net.IPAddress.Parse("10.0.0.10"));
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
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access");
    })
    .ConfigureCookies(o => o.Cookie.SameSite = SameSiteMode.Lax); // IdP on another site

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseForwardedHeaders();   // FIRST, before anything auth-related
app.UsePathBase("/app");     // BFF mounted at /app

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.Run();
```

nginx:
```nginx
location /app/ {
    proxy_pass http://bff:5000;          # keep /app prefix (UsePathBase strips it)
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Host $host;
    proxy_buffer_size 128k;              # large OIDC headers/cookies
    proxy_buffers 4 256k;
}
```

Also:
- Register the redirect URIs including the path: `https://your-host/app/signin-oidc` and `https://your-host/app/signout-callback-oidc` at the IdP.
- SPA should use `/app/bff/login`, `/app/bff/user`, etc.
- Use `SameSite=Lax` if the IdP is on a different site — with `Strict` the cookie isn't sent after the cross-site redirect and the user appears logged out.
- Multiple instances behind nginx: shared Data Protection keys and server-side session store.
