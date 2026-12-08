# Redirect loop caused by SameSite=Strict

## What's wrong

The OIDC callback is a cross-site navigation: IdentityServer (identity.example.com) sends the browser back to your `/signin-oidc` (usually via a form POST with `response_mode=form_post`, or a redirect). With `SameSite=Strict`, the browser **does not send cookies** on requests initiated from another site. So:

1. The correlation and nonce cookies set before the challenge aren't sent on the callback → the handler fails ("Correlation failed"), or
2. The auth cookie is issued during the callback but the subsequent redirect back to your original URL is still part of the cross-site navigation chain, so the browser won't send the Strict cookie → your app sees an unauthenticated user → challenges again → IdentityServer has an SSO session and immediately redirects back → loop.

## Fix

Use `SameSite=Lax` (the default for the cookie handler) for the session cookie. Lax cookies are sent on top-level GET navigations from other sites, which is what the post-login redirect is. The OIDC handler's correlation/nonce cookies use `SameSite=None; Secure` by default because form_post is a cross-site POST — don't override those to Strict.

```csharp
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.OpenIdConnect;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(options =>
{
    options.DefaultScheme = CookieAuthenticationDefaults.AuthenticationScheme;
    options.DefaultChallengeScheme = OpenIdConnectDefaults.AuthenticationScheme;
})
.AddCookie(options =>
{
    options.Cookie.SameSite = SameSiteMode.Lax;               // NOT Strict
    options.Cookie.SecurePolicy = CookieSecurePolicy.Always;
    options.Cookie.HttpOnly = true;
})
.AddOpenIdConnect(options =>
{
    var auth = builder.Configuration.GetSection("Authentication");
    options.Authority = auth["Authority"];
    options.ClientId = auth["ClientId"];
    options.ClientSecret = auth["ClientSecret"];
    options.ResponseType = "code";
    options.SaveTokens = true;
    options.MapInboundClaims = false;

    // leave the defaults (SameSite=None, Secure) for these
    options.CorrelationCookie.SecurePolicy = CookieSecurePolicy.Always;
    options.NonceCookie.SecurePolicy = CookieSecurePolicy.Always;
});

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseHttpsRedirection();
app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!").RequireAuthorization();

app.Run();
```

Other checks:
- Run over HTTPS — `SameSite=None` cookies require `Secure`; over HTTP they're dropped, causing the same symptom. Behind a reverse proxy, use `UseForwardedHeaders` so the app knows it's HTTPS.
- Make sure `UseAuthentication()` comes before `UseAuthorization()`.
- If you have a global `CookiePolicyOptions.MinimumSameSitePolicy = Strict`, change it to Lax.
- If you really want Strict, a workaround is to have the callback land on a page that does a same-site client-side redirect, but Lax is the standard answer.
