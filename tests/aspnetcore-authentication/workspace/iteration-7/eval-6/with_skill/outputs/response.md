# Sign-out endpoint at /logout

## Program.cs

```csharp
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.OpenIdConnect;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(options =>
{
    options.DefaultScheme = CookieAuthenticationDefaults.AuthenticationScheme;
    options.DefaultChallengeScheme = OpenIdConnectDefaults.AuthenticationScheme;
    options.DefaultSignOutScheme = OpenIdConnectDefaults.AuthenticationScheme;
})
.AddCookie(CookieAuthenticationDefaults.AuthenticationScheme, options =>
{
    options.Cookie.SameSite = SameSiteMode.Lax;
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
    options.SaveTokens = true;              // keeps the id_token, sent as id_token_hint on logout
    options.MapInboundClaims = false;
    options.TokenValidationParameters = new TokenValidationParameters
    {
        NameClaimType = "name",
        RoleClaimType = "role"
    };
    options.SignedOutCallbackPath = "/signout-callback-oidc"; // the default
    options.SignedOutRedirectUri = "/";
});

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!");

// POST: a cross-site <img src="/logout"> can't log users out
app.MapPost("/logout", async (HttpContext ctx) =>
{
    // 1. Clear the local session cookie
    await ctx.SignOutAsync(CookieAuthenticationDefaults.AuthenticationScheme);

    // 2. Redirect to IdentityServer's end_session endpoint to end the IdP session
    await ctx.SignOutAsync(OpenIdConnectDefaults.AuthenticationScheme,
        new AuthenticationProperties { RedirectUri = "/" });
}).RequireAuthorization();

app.Run();
```

If you also want a link-based GET endpoint, you can use `Results.SignOut`:

```csharp
app.MapGet("/logout", () => Results.SignOut(
    new AuthenticationProperties { RedirectUri = "/" },
    new[] { CookieAuthenticationDefaults.AuthenticationScheme, OpenIdConnectDefaults.AuthenticationScheme }));
```

For CSRF safety, POST with an antiforgery token is preferred.

## The sign-out flow
1. **`SignOutAsync("Cookies")`:** deletes the local auth cookie. The user is now signed out of *your app only*.
2. **`SignOutAsync("oidc")`:** the OIDC handler builds a redirect to IdentityServer's `end_session_endpoint` (`/connect/endsession`). It includes `id_token_hint` (the saved id_token), `post_logout_redirect_uri` (`https://<app>/signout-callback-oidc`) and `state`.
3. **IdentityServer:** shows the logout page (or skips it when the hint is valid) and deletes its own session cookie.
4. **Other clients:** IdentityServer tells the other clients in the same session to log out, through front-channel logout (iframes) and/or back-channel logout (server-to-server logout tokens).
5. **Back to your app:** IdentityServer redirects to `/signout-callback-oidc`. The handler checks `state` and sends the user to `RedirectUri` (`/`).

**Why both calls are needed:** calling only `SignOutAsync("Cookies")` leaves the IdentityServer session active. The next request that needs login challenges the user, IdentityServer logs them in silently, and they look like they were never signed out.

**IdentityServer client:** register `PostLogoutRedirectUris = { "https://<app>/signout-callback-oidc" }`. If you want logout notifications from IdentityServer, also set `FrontChannelLogoutUri` or `BackChannelLogoutUri`.
