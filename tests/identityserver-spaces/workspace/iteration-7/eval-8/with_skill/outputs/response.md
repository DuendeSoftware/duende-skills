# `__Host-` cookie names with path-based spaces

## Why sign-in throws

Browsers only accept a `__Host-` cookie if it has `Secure`, **no `Domain`, and `Path=/`**.

In path-based spaces, IdentityServer sets each cookie's `Path` to the space's base path, which is the hosting `PathBase` plus the space path, for example `/t/acme`. This applies to the session cookie, the external cookie, message cookies and the check-session cookie, and it keeps each space's cookies separate. IdentityServer wraps `options.Cookie` and overrides only `Path`, so a `Path = "/"` you set yourself is ignored.

A `__Host-` cookie with `Path=/t/acme` is invalid, so IdentityServer throws an `InvalidOperationException` whenever the resolved path isn't `/`. That means any path-based space, and also any non-empty hosting `PathBase`. Origin-only spaces on `/` don't hit this.

## Fix

Use the `__Secure-` prefix. It requires only `Secure` and allows a narrower path:

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.Authentication.CookieName = "__Secure-idsrv";
})
    .AddSpaces(o => o.SpacePathPrefix = "/t");

builder.Services.ConfigureApplicationCookie(o =>
{
    o.Cookie.Name = "__Secure-idsrv";
    o.Cookie.SecurePolicy = CookieSecurePolicy.Always;
    o.Cookie.SameSite = SameSiteMode.None;
    // Don't set Path. IdentityServer sets it per space.
    // Don't assign a new CookieBuilder. That removes IdentityServer's wrapping.
});
```

Also check:

- `UseSpaceResolution()` must run **before** `UseIdentityServer()`, otherwise the space path isn't known when the cookie is written.
- Only use `__Host-` if every space is origin-based, the app runs at `/`, and there is no `PathBase`.

## What happens to existing cookies

- Existing cookies with `Path=/`, from before Spaces or from the old cookie name, are **not migrated or removed** automatically.
- After you rename the cookie, IdentityServer ignores the old one, so users have to sign in again. The stale cookies stay until they expire. A cookie at `/` is also sent to every space path. That doesn't break isolation, because session data lives in each space's own store and Data Protection is partitioned per space, but it is clutter. Expire the old cookies yourself if you want them gone, for example with a small middleware or on logout:
```csharp
context.Response.Cookies.Delete("__Host-idsrv", new CookieOptions { Path = "/", Secure = true });
context.Response.Cookies.Delete("idsrv.session", new CookieOptions { Path = "/", Secure = true });
```

## Note

Scoping cookies by path is **not a security boundary**. Any page on the same host can still read or set cookies for other paths. Don't host untrusted apps on the same host as your spaces. If you need hard separation, give tenants their own origins.
