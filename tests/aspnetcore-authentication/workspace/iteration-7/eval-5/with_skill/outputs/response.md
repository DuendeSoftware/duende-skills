# Custom authorize parameters and a custom error page

Use the OIDC handler events:
- **`OnRedirectToIdentityProvider`** changes the authorize request. That is where you set `acr_values` and `login_hint`.
- **`OnRemoteFailure`** catches failed logins (for example `access_denied` or a correlation failure) and sends the user to `/auth-error`.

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
})
.AddCookie(options =>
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
    options.SaveTokens = true;
    options.MapInboundClaims = false;
    options.TokenValidationParameters = new TokenValidationParameters
    {
        NameClaimType = "name",
        RoleClaimType = "role"
    };

    options.Events = new OpenIdConnectEvents
    {
        OnRedirectToIdentityProvider = context =>
        {
            context.ProtocolMessage.AcrValues = "tenant:myorg";

            // The caller passes the email in AuthenticationProperties
            if (context.Properties.Items.TryGetValue("login_hint", out var hint)
                && !string.IsNullOrEmpty(hint))
            {
                context.ProtocolMessage.LoginHint = hint;
            }
            return Task.CompletedTask;
        },

        OnRemoteFailure = context =>
        {
            context.HandleResponse(); // skip the default exception/error page
            var message = context.Failure?.Message ?? "Unknown error";
            context.Response.Redirect("/auth-error?message=" + Uri.EscapeDataString(message));
            return Task.CompletedTask;
        }
    };
});

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!").RequireAuthorization();

// Start a login with a known email, e.g. /login?email=alice@example.com
app.MapGet("/login", (string? email, string? returnUrl) =>
{
    var props = new AuthenticationProperties
    {
        RedirectUri = string.IsNullOrEmpty(returnUrl) || !returnUrl.StartsWith('/') ? "/" : returnUrl
    };
    if (!string.IsNullOrWhiteSpace(email))
        props.Items["login_hint"] = email;

    return Results.Challenge(props, new[] { OpenIdConnectDefaults.AuthenticationScheme });
});

app.MapGet("/auth-error", (string? message) =>
    Results.Content($"<h1>Sign-in failed</h1><p>{System.Net.WebUtility.HtmlEncode(message)}</p>", "text/html"))
   .AllowAnonymous();

app.Run();
```

## Notes
- **Where the hint comes from:** `login_hint` is only a hint for IdentityServer, so it pre-fills the username. Pass it through `AuthenticationProperties.Items`. You can also set it directly with `context.ProtocolMessage.LoginHint = "user@example.com"`.
- **Reading the values in IdentityServer:** `AuthorizationRequest.AcrValues` contains `tenant:myorg`, and `AuthorizationRequest.Tenant` is parsed from it. `LoginHint` is available on the same object.
- **Avoiding a loop:** `/auth-error` must allow anonymous access. If it required login, a failed login would loop back into another challenge.
- **What to show users:** don't put sensitive details from the exception on the page. Log `context.Failure` and show a generic message.
