# Custom authorize parameters and custom error handling

Use the OIDC handler events: `OnRedirectToIdentityProvider` to add parameters, and `OnRemoteFailure` (plus `OnAccessDenied`) to redirect to `/auth-error`.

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
    options.SaveTokens = true;
    options.MapInboundClaims = false;
    options.Scope.Add("profile");

    options.Events = new OpenIdConnectEvents
    {
        OnRedirectToIdentityProvider = context =>
        {
            context.ProtocolMessage.AcrValues = "tenant:myorg";

            // login hint passed in via AuthenticationProperties when challenging
            if (context.Properties.Items.TryGetValue("login_hint", out var hint) &&
                !string.IsNullOrEmpty(hint))
            {
                context.ProtocolMessage.LoginHint = hint;
            }
            return Task.CompletedTask;
        },

        OnRemoteFailure = context =>
        {
            var message = Uri.EscapeDataString(context.Failure?.Message ?? "unknown");
            context.Response.Redirect($"/auth-error?message={message}");
            context.HandleResponse(); // stop default exception
            return Task.CompletedTask;
        },

        OnAccessDenied = context =>
        {
            context.Response.Redirect("/auth-error?message=access_denied");
            context.HandleResponse();
            return Task.CompletedTask;
        }
    };
});

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseHttpsRedirection();
app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!").RequireAuthorization();

// trigger login with an email hint, e.g. /login?email=alice@myorg.com
app.MapGet("/login", (string? email, string? returnUrl) =>
{
    var props = new AuthenticationProperties { RedirectUri = returnUrl ?? "/" };
    if (!string.IsNullOrEmpty(email)) props.Items["login_hint"] = email;
    return Results.Challenge(props, new[] { OpenIdConnectDefaults.AuthenticationScheme });
});

app.MapGet("/auth-error", (string? message) =>
    Results.Content($"<h1>Sign-in failed</h1><p>{System.Net.WebUtility.HtmlEncode(message)}</p>", "text/html"));

app.Run();
```

Notes:
- `acr_values` with `tenant:` is understood by IdentityServer and available in the login page via `IIdentityServerInteractionService.GetAuthorizationContextAsync(returnUrl)` → `Tenant`, and `LoginHint` likewise.
- Before the user is logged in you don't know their email, so get it from a form/query and pass it via `AuthenticationProperties.Items`; alternatively `options.AdditionalAuthorizationParameters` (.NET 9+) for static values.
- HTML-encode the error message (done above) and avoid leaking details in production.
