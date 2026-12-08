# `__Host-` cookie prefix with PathBase /identity

## Why
Cookies with the `__Host-` prefix must, per the cookie spec, be `Secure`, have **no Domain**, and use **`Path=/`**. ASP.NET Core sets the cookie path from `PathBase` by default, so with `/identity` the cookie path is `/identity`. 8.1 now validates the prefix rules (as ASP.NET Core also does) and throws `InvalidOperationException` instead of silently issuing a cookie that browsers would reject. Before, browsers dropped the cookie, which caused confusing login loops.

## Fixes (pick one)
1. **Force the path to `/`** and keep the `__Host-` name:
```csharp
builder.Services.ConfigureApplicationCookie(o => { }); // if using ASP.NET Identity
builder.Services.Configure<CookieAuthenticationOptions>(IdentityServerConstants.DefaultCookieAuthenticationScheme, o =>
{
    o.Cookie.Name = "__Host-idsrv";
    o.Cookie.Path = "/";
    o.Cookie.SecurePolicy = CookieSecurePolicy.Always;
    o.Cookie.Domain = null;
});
```
The cookie is then sent to the whole host. That's fine if the host is dedicated to IdentityServer.

2. **Use the `__Secure-` prefix** (for example `__Secure-idsrv`). It only requires `Secure` and allows `Path=/identity`. This is the better choice when you share the host with other apps.

Also check that the session (`idsrv.session`) and external cookies follow the same rules, and that HTTPS is enforced (including `ForwardedHeaders` behind a proxy so that `Secure` is applied).
