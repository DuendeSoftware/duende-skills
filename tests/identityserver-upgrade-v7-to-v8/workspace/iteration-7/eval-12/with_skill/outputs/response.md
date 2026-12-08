# `InvalidOperationException` with `__Host-` cookies under PathBase in 8.1

## Why it happens

In 8.1, the session cookie, the `idsrv.external` cookie and the cookie for the configured authentication scheme are **scoped to IdentityServer's base path**. With `PathBase` set to `/identity`, they're written with `Path=/identity`. This happens even if you don't use Spaces, and any explicit `options.Cookie.Path` is **ignored** for these cookies.

The `__Host-` cookie prefix has strict browser rules: the cookie must be `Secure`, must not have a `Domain`, and **must have `Path=/`**. ASP.NET Core enforces this rule, so a `__Host-` cookie with a non-`/` path throws `InvalidOperationException` when the cookie is issued at sign-in.

## The fix: use the `__Secure-` prefix

`__Secure-` only requires the `Secure` attribute, so it works with any path.

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.Authentication.CookieAuthenticationScheme = null; // default IdentityServer cookie
})
...;

builder.Services.ConfigureApplicationCookie(o =>      // or PostConfigure the "idsrv" scheme
{
    o.Cookie.Name = "__Secure-idsrv";
    o.Cookie.SecurePolicy = CookieSecurePolicy.Always;
    o.Cookie.SameSite = SameSiteMode.Lax;
    // Path is set by IdentityServer to /identity; don't set it
});

// if you renamed it via the IdentityServer cookie scheme:
builder.Services.PostConfigure<CookieAuthenticationOptions>(
    IdentityServerConstants.DefaultCookieAuthenticationScheme,
    o => o.Cookie.Name = "__Secure-idsrv");
```

`__Secure-` keeps you safe from insecure-origin overwrite. You lose the `__Host-` guarantee that the cookie is host-only with `Path=/`, so **don't set a `Domain`** on it.

## What to expect after the change

- **Users will be signed out once.** Their browsers still have the old `__Host-idsrv` cookie with `Path=/`, which IdentityServer no longer reads. 8.1 doesn't remove old `Path=/` cookies, and they don't end sessions. They just sit there until they expire. If you want to clean them up, expire `__Host-idsrv` (with `Path=/`) once, from a sign-in or sign-out page.
- If other cookies have the `__Host-` prefix and a scoped path (for example, a custom external scheme), rename them the same way.
- If something depends on the cookie path being `/` (another app at the root sharing the cookie), you'll need to redesign that, because the path is now always the IdentityServer base path.

More 8.1 behavioral changes (session replacement, password defaults and more): https://docs.duendesoftware.com/identityserver/upgrades/v8_0-to-v8_1/
