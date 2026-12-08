# Logout flow

## Program.cs

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.UserInteraction.LoginUrl = "/Account/Login";
    options.UserInteraction.LogoutUrl = "/Account/Logout";
    options.UserInteraction.LogoutIdParameter = "logoutId";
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
        BackChannelLogoutUri = "https://app.example.com/bff/backchannel",
        BackChannelLogoutSessionRequired = true,
        AllowedScopes = { "openid", "profile", "email", "api1" },
        RequireConsent = true
    },
    // spa.app unchanged
})
```

Back-channel logout is sent server-to-server by IdentityServer automatically when the session ends (via `IBackChannelLogoutService`), as long as the user's session tracked that client (server-side sessions recommended: `.AddServerSideSessions()`).

## Pages/Account/Logout/Index.cshtml.cs

```csharp
[AllowAnonymous]
public class Index : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    private readonly IEventService _events;
    public Index(IIdentityServerInteractionService i, IEventService e) { _interaction = i; _events = e; }

    [BindProperty] public string? LogoutId { get; set; }

    public async Task<IActionResult> OnGet(string? logoutId)
    {
        LogoutId = logoutId;
        var context = await _interaction.GetLogoutContextAsync(logoutId);
        // skip prompt if request is authenticated (came from a client with id_token_hint)
        if (User.Identity?.IsAuthenticated != true || context?.ShowSignoutPrompt == false)
            return await OnPost();
        return Page(); // "Do you want to sign out?"
    }

    public async Task<IActionResult> OnPost()
    {
        if (User.Identity?.IsAuthenticated == true)
        {
            // ensure a logoutId exists so we have context after signing out
            LogoutId ??= await _interaction.CreateLogoutContextAsync();

            await HttpContext.SignOutAsync(); // removes IdentityServer session cookie
            await _events.RaiseAsync(new UserLogoutSuccessEvent(User.GetSubjectId(), User.GetDisplayName()));

            // external IdP sign-out
            var idp = User.FindFirst(JwtClaimTypes.IdentityProvider)?.Value;
            if (idp != null && idp != IdentityServerConstants.LocalIdentityProvider)
            {
                var url = Url.Page("/Account/Logout/LoggedOut", new { logoutId = LogoutId });
                return SignOut(new AuthenticationProperties { RedirectUri = url }, idp);
            }
        }
        return RedirectToPage("/Account/Logout/LoggedOut", new { logoutId = LogoutId });
    }
}
```

## Pages/Account/Logout/LoggedOut.cshtml.cs

```csharp
[AllowAnonymous]
public class LoggedOut : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    public LoggedOut(IIdentityServerInteractionService i) => _interaction = i;

    public string? PostLogoutRedirectUri { get; set; }
    public string? ClientName { get; set; }
    public string? SignOutIframeUrl { get; set; }
    public bool AutomaticRedirectAfterSignOut { get; set; } = true;

    public async Task OnGet(string? logoutId)
    {
        var ctx = await _interaction.GetLogoutContextAsync(logoutId);
        PostLogoutRedirectUri = ctx?.PostLogoutRedirectUri; // already validated against client config
        ClientName = string.IsNullOrEmpty(ctx?.ClientName) ? ctx?.ClientId : ctx.ClientName;
        SignOutIframeUrl = ctx?.SignOutIFrameUrl;
    }
}
```

## Pages/Account/Logout/LoggedOut.cshtml

```cshtml
@page
@model LoggedOut
<h1>You are now logged out</h1>
@if (Model.PostLogoutRedirectUri != null)
{
    <p>Click <a class="PostLogoutRedirectUri" href="@Model.PostLogoutRedirectUri">here</a> to return to @Model.ClientName.</p>
}
@if (Model.SignOutIframeUrl != null)
{
    <!-- front-channel logout notifications to all clients -->
    <iframe width="0" height="0" class="signout" src="@Model.SignOutIframeUrl"></iframe>
}
@section scripts {
    @if (Model.AutomaticRedirectAfterSignOut)
    {
        <script src="~/js/signout-redirect.js"></script>
    }
}
```

`wwwroot/js/signout-redirect.js` (external file to satisfy CSP):

```js
window.addEventListener("load", function () {
    var a = document.querySelector("a.PostLogoutRedirectUri");
    if (a) { window.location = a.href; }
});
```

The iframe loads before the `load` event fires, so front-channel notifications complete before the redirect.
