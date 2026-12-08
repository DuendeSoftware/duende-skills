# `__Host-` cookie with path-based spaces

**Why it throws:** the `__Host-` prefix requires the cookie to be `Secure`, have **no Domain**, and have **`Path=/`**. With spaces under `/t/{name}`, the session cookie path is set to the space's PathBase (`/t/acme`) so that each tenant gets its own session. That violates the `__Host-` rules. ASP.NET Core / Spaces validates this and throws, and browsers would reject the cookie anyway.

**Fix:**
- Use `__Secure-idsrv` (requires Secure only, allows any path), or a plain name. Keep per-space paths.
- Or, if you really want `__Host-`, use host-based spaces (`acme.login.example.com`) so the path can be `/`.
- Don't force `Path=/` with a shared name under path-based spaces. Tenants would then share one session cookie, which means cross-tenant SSO and session leaks.

```csharp
builder.Services.AddIdentityServer(o =>
{
    o.Authentication.CookieAuthenticationScheme = null; // default
});
builder.Services.ConfigureApplicationCookie(o =>
{
    o.Cookie.Name = "__Secure-idsrv";
    o.Cookie.SecurePolicy = CookieSecurePolicy.Always;
    o.Cookie.SameSite = SameSiteMode.Lax;
});
```

**Old cookies:** browsers keep cookies with the old name or path (`idsrv`, `Path=/`) until they expire. The server no longer reads them, so users are signed out once and must log in again. Server-side sessions tied to them are orphaned until cleanup. A stale `Path=/` cookie is sent to every space but ignored. You can delete it explicitly on the next request if you want to tidy up.
