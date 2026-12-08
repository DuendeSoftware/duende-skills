# Logout flow

## Program.cs

```csharp
builder.Services.AddIdentityServer(options =>
    {
        options.UserInteraction.LoginUrl = "/Account/Login";
        // must be set explicitly – NOT inferred from the cookie handler
        options.UserInteraction.LogoutUrl = "/Account/Logout";
        options.UserInteraction.LogoutIdParameter = "logoutId"; // default
    })
    .AddInMemoryClients(new List<Client>
    {
        new Client
        {
            ClientId = "web.app",
            ClientName = "Web Application",
            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            ClientSecrets = { new Secret("secret".Sha256()) },
            RedirectUris = { "https://app.example.com/signin-oidc" },
            PostLogoutRedirectUris = { "https://app.example.com/signout-callback-oidc" },
            AllowedScopes = { "openid", "profile", "email", "api1" },
            RequireConsent = true,

            BackChannelLogoutUri = "https://app.example.com/bff/backchannel",
            BackChannelLogoutSessionRequired = true
        },
        // spa.app unchanged (optionally FrontChannelLogoutUri = "https://spa.example.com/signout-oidc")
    })
```

Back-channel logout is triggered automatically by `HttpContext.SignOutAsync()`: IdentityServer's `IBackChannelLogoutService` POSTs a `logout+jwt` logout token server-to-server to `BackChannelLogoutUri`. This is the recommended mechanism for cross-site setups, since front-channel iframes depend on third-party cookies. On the client side the BFF framework handles `/bff/backchannel` out of the box.

## Pages/Account/Logout.cshtml.cs

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Extensions;
using Duende.IdentityServer.Services;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;

[SecurityHeaders]
public class LogoutModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    public LogoutModel(IIdentityServerInteractionService interaction) => _interaction = interaction;

    [BindProperty] public string? LogoutId { get; set; }

    public async Task<IActionResult> OnGet(string? logoutId)
    {
        LogoutId = logoutId;

        var context = await _interaction.GetLogoutContextAsync(logoutId);
        // If the request was authenticated by the client (valid id_token_hint) we can skip the prompt
        if (User.Identity?.IsAuthenticated != true || context?.ShowSignoutPrompt == false)
            return await OnPost();

        return Page(); // "Do you want to sign out?" confirmation (CSRF protection)
    }

    public async Task<IActionResult> OnPost()
    {
        if (User.Identity?.IsAuthenticated == true)
        {
            // make sure we have a logoutId to carry state to the LoggedOut page
            LogoutId ??= await _interaction.CreateLogoutContextAsync();

            // 1. end the IdentityServer session (also triggers back-channel notifications)
            await HttpContext.SignOutAsync();

            // 2. federated sign-out from external IdP if needed
            var idp = User.FindFirst(JwtClaimTypes.IdentityProvider)?.Value;
            if (idp != null && idp != IdentityServerConstants.LocalIdentityProvider)
            {
                var provider = HttpContext.RequestServices
                    .GetRequiredService<IAuthenticationHandlerProvider>();
                var handler = await provider.GetHandlerAsync(HttpContext, idp);
                if (handler is IAuthenticationSignOutHandler)
                {
                    var url = Url.Page("/Account/LoggedOut", new { logoutId = LogoutId });
                    return SignOut(new AuthenticationProperties { RedirectUri = url }, idp);
                }
            }
        }

        return RedirectToPage("/Account/LoggedOut", new { logoutId = LogoutId });
    }
}
```

`Logout.cshtml`:

```html
@page
@model LogoutModel
<h1>Logout</h1>
<p>Would you like to logout?</p>
<form method="post">
    <input type="hidden" asp-for="LogoutId" />
    <button>Yes</button>
</form>
```

## Pages/Account/LoggedOut.cshtml.cs

```csharp
public class LoggedOutModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    public LoggedOutModel(IIdentityServerInteractionService interaction) => _interaction = interaction;

    public string? PostLogoutRedirectUri { get; set; }
    public string? ClientName { get; set; }
    public string? SignOutIframeUrl { get; set; }
    public bool AutomaticRedirectAfterSignOut { get; set; } = true;

    public async Task OnGet(string? logoutId)
    {
        var context = await _interaction.GetLogoutContextAsync(logoutId);

        PostLogoutRedirectUri = context?.PostLogoutRedirectUri; // already validated against client config
        ClientName = string.IsNullOrEmpty(context?.ClientName) ? context?.ClientId : context.ClientName;
        SignOutIframeUrl = context?.SignOutIFrameUrl;            // front-channel notifications
    }
}
```

`LoggedOut.cshtml`:

```html
@page
@model LoggedOutModel

<h1>You are now logged out</h1>

@if (Model.PostLogoutRedirectUri != null)
{
    <p>Click <a class="PostLogoutRedirectUri" href="@Model.PostLogoutRedirectUri">here</a> to return to @Model.ClientName.</p>
}

@if (Model.SignOutIframeUrl != null)
{
    <iframe width="0" height="0" class="signout" src="@Model.SignOutIframeUrl"></iframe>
}

@section scripts {
    @if (Model.AutomaticRedirectAfterSignOut && Model.PostLogoutRedirectUri != null)
    {
        <script src="~/js/signout-redirect.js"></script>
    }
}
```

`wwwroot/js/signout-redirect.js` (external file, CSP friendly):

```js
window.addEventListener("load", function () {
    var a = document.querySelector("a.PostLogoutRedirectUri");
    if (a) {
        // give the front-channel iframe a moment to load
        setTimeout(function () { window.location = a.href; }, 1000);
    }
});
```

Summary of steps: end the IdentityServer session → sign out of the external IdP (if used) → notify clients (back-channel automatic, front-channel via `SignOutIFrameUrl` iframe) → redirect to the validated `PostLogoutRedirectUri`.
