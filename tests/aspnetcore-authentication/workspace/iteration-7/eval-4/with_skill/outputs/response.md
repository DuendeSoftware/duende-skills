# Redirect loop caused by `SameSiteMode.Strict`

## What's going wrong
The login sequence looks like this:

1. Your app challenges the user and redirects them to IdentityServer. The handler sets *correlation* and *nonce* cookies first.
2. The user logs in on `identity.example.com`. That is a different site from your app.
3. IdentityServer sends the user back to `/signin-oidc`. With the default `response_mode=form_post` this is a cross-site POST; with `query` it is a cross-site top-level redirect.

With `SameSite=Strict`, the browser does **not** send cookies on a request that starts on another site. The result:
- The correlation and nonce cookies are missing on the callback, so it fails ("Correlation failed"). Or:
- The auth cookie is set during the cross-site callback response, but it isn't sent on the redirect back to your page. The app still thinks the user is anonymous and challenges again. That challenge goes to IdentityServer, which logs the user in silently and sends them back. The loop repeats.

## Fix
Use `Lax` (or `None` + `Secure`) for the auth cookie, never `Strict`:

```csharp
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.OpenIdConnect;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(options =>
{
    options.DefaultScheme = CookieAuthenticationDefaults.AuthenticationScheme;
    options.DefaultChallengeScheme = OpenIdConnectDefaults.AuthenticationScheme;
})
.AddCookie(CookieAuthenticationDefaults.AuthenticationScheme, options =>
{
    options.Cookie.Name = "webapp";
    options.Cookie.SameSite = SameSiteMode.Lax;            // NOT Strict
    options.Cookie.SecurePolicy = CookieSecurePolicy.Always;
    options.Cookie.HttpOnly = true;
})
.AddOpenIdConnect(OpenIdConnectDefaults.AuthenticationScheme, options =>
{
    options.Authority = builder.Configuration["Authentication:Authority"];
    options.ClientId = builder.Configuration["Authentication:ClientId"];
    options.ClientSecret = builder.Configuration["Authentication:ClientSecret"];
    options.ResponseType = "code";
    options.Scope.Clear();
    options.Scope.Add("openid");
    options.Scope.Add("profile");
    options.SaveTokens = true;
    options.MapInboundClaims = false;
    options.TokenValidationParameters = new TokenValidationParameters
    {
        NameClaimType = "name",
        RoleClaimType = "role"
    };
});

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseHttpsRedirection();
app.UseAuthentication();   // before UseAuthorization
app.UseAuthorization();

app.MapGet("/", () => "Hello World!").RequireAuthorization();

app.Run();
```

## Other causes of the same symptom
- **HTTPS:** `SameSite=None` cookies need `Secure`, so the app must run on HTTPS. Behind a proxy, add `UseForwardedHeaders` so the app knows the original request was HTTPS.
- **Middleware order:** `UseAuthentication` missing, or placed after `UseAuthorization`.
- **Cookie size:** a cookie over 4KB gets dropped by the browser. Trim claims or use an `ITicketStore`.
- **Global cookie policy:** a global `CookiePolicyOptions.MinimumSameSitePolicy = Strict` overrides the per-cookie setting.
- **Diagnosis:** in the browser dev tools Network tab, check `/signin-oidc`. See whether `Set-Cookie` is present and whether the cookie is sent on the next request.

If you need CSRF protection, keep it with antiforgery tokens rather than `Strict`.
