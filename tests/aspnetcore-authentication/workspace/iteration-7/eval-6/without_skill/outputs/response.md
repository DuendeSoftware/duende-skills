# Sign-out endpoint

```csharp
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.OpenIdConnect;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(options =>
{
    options.DefaultScheme = CookieAuthenticationDefaults.AuthenticationScheme;
    options.DefaultChallengeScheme = OpenIdConnectDefaults.AuthenticationScheme;
})
.AddCookie()
.AddOpenIdConnect(options =>
{
    var auth = builder.Configuration.GetSection("Authentication");
    options.Authority = auth["Authority"];
    options.ClientId = auth["ClientId"];
    options.ClientSecret = auth["ClientSecret"];
    options.ResponseType = "code";
    options.SaveTokens = true;              // stores id_token -> sent as id_token_hint at logout
    options.MapInboundClaims = false;
    options.SignedOutCallbackPath = "/signout-callback-oidc"; // default
    options.SignedOutRedirectUri = "/";
});

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseHttpsRedirection();
app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!").RequireAuthorization();

// POST to protect against CSRF-triggered logout
app.MapPost("/logout", () => Results.SignOut(
        new AuthenticationProperties { RedirectUri = "/" },
        new[]
        {
            CookieAuthenticationDefaults.AuthenticationScheme,
            OpenIdConnectDefaults.AuthenticationScheme
        }))
   .RequireAuthorization();

app.Run();
```

(Use `MapGet` if you need a simple link, but POST + antiforgery is safer.)

## The flow

1. User hits `/logout`. `SignOut` with the **cookie** scheme deletes the local session cookie.
2. `SignOut` with the **OIDC** scheme builds an RP-initiated logout request and redirects the browser to IdentityServer's `end_session_endpoint` with `id_token_hint` (from saved tokens), `post_logout_redirect_uri` (`https://app/signout-callback-oidc`) and `state`.
3. IdentityServer clears its own SSO session cookie, optionally shows a logout prompt, and notifies other client apps via front-channel (iframes) / back-channel logout.
4. IdentityServer redirects back to `/signout-callback-oidc`; the OIDC handler validates state and redirects to `RedirectUri` ("/").

If you only clear the local cookie, the user is immediately signed back in on the next request because the IdentityServer session is still alive. Ensure the client's `PostLogoutRedirectUris` in IdentityServer contains `https://<app>/signout-callback-oidc`.
