# Login page with Razor Pages

## Program.cs (options)

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.UserInteraction.LoginUrl = "/Account/Login";
    options.UserInteraction.LoginReturnUrlParameter = "returnUrl";
    options.UserInteraction.LogoutUrl = "/Account/Logout";
    options.UserInteraction.ConsentUrl = "/Consent";
    options.UserInteraction.ErrorUrl = "/Home/Error";
})
```

## Pages/Account/Login.cshtml.cs

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Events;
using Duende.IdentityServer.Services;
using Duende.IdentityServer.Stores;
using Duende.IdentityServer.Test;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using System.ComponentModel.DataAnnotations;

namespace IdentityServer.Pages.Account;

[SecurityHeaders]
[AllowAnonymous]
public class LoginModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    private readonly TestUserStore _users;
    private readonly IEventService _events;

    public LoginModel(IIdentityServerInteractionService interaction, TestUserStore users, IEventService events)
    {
        _interaction = interaction;
        _users = users;
        _events = events;
    }

    [BindProperty] public InputModel Input { get; set; } = new();
    public string? ClientName { get; set; }

    public class InputModel
    {
        [Required] public string? Username { get; set; }
        [Required] public string? Password { get; set; }
        public bool RememberLogin { get; set; }
        public string? ReturnUrl { get; set; }
        public string? Button { get; set; }
    }

    public async Task<IActionResult> OnGet(string? returnUrl)
    {
        Input.ReturnUrl = returnUrl;
        var context = await _interaction.GetAuthorizationContextAsync(returnUrl);
        ClientName = context?.Client.ClientName ?? context?.Client.ClientId;
        Input.Username = context?.LoginHint;
        return Page();
    }

    public async Task<IActionResult> OnPost()
    {
        var context = await _interaction.GetAuthorizationContextAsync(Input.ReturnUrl);
        ClientName = context?.Client.ClientName ?? context?.Client.ClientId;

        if (Input.Button != "login")
        {
            if (context != null)
            {
                await _interaction.DenyAuthorizationAsync(context, AuthorizationError.AccessDenied);
                return Redirect(Input.ReturnUrl!);
            }
            return Redirect("~/");
        }

        if (ModelState.IsValid)
        {
            if (_users.ValidateCredentials(Input.Username!, Input.Password!))
            {
                var user = _users.FindByUsername(Input.Username!);
                await _events.RaiseAsync(new UserLoginSuccessEvent(user.Username, user.SubjectId, user.Username, clientId: context?.Client.ClientId));

                var props = new AuthenticationProperties();
                if (Input.RememberLogin)
                {
                    props.IsPersistent = true;
                    props.ExpiresUtc = DateTimeOffset.UtcNow.AddDays(30);
                }

                var isuser = new IdentityServerUser(user.SubjectId)
                {
                    DisplayName = user.Username,
                    IdentityProvider = IdentityServerConstants.LocalIdentityProvider,
                    AuthenticationTime = DateTime.UtcNow
                };
                await HttpContext.SignInAsync(isuser, props);

                // Open-redirect protection
                if (context != null)
                {
                    // returnUrl is a valid authorize callback URL
                    return Redirect(Input.ReturnUrl!);
                }
                if (Url.IsLocalUrl(Input.ReturnUrl))
                    return Redirect(Input.ReturnUrl!);
                if (string.IsNullOrEmpty(Input.ReturnUrl))
                    return Redirect("~/");

                throw new InvalidOperationException("Invalid return URL");
            }

            await _events.RaiseAsync(new UserLoginFailureEvent(Input.Username, "invalid credentials", clientId: context?.Client.ClientId));
            ModelState.AddModelError(string.Empty, "Invalid username or password");
        }
        return Page();
    }
}
```

Note: `_interaction.IsValidReturnUrl(returnUrl)` can be used as an alternative check. `TestUserStore` is registered by `AddTestUsers`.

## Pages/Account/Login.cshtml

```cshtml
@page
@model IdentityServer.Pages.Account.LoginModel

<h1>Login</h1>
@if (Model.ClientName != null)
{
    <p>Signing in to <strong>@Model.ClientName</strong></p>
}
<div asp-validation-summary="All" class="text-danger"></div>
<form method="post">
    <input type="hidden" asp-for="Input.ReturnUrl" />
    <input asp-for="Input.Username" placeholder="Username" autofocus />
    <input asp-for="Input.Password" type="password" placeholder="Password" autocomplete="off" />
    <label><input asp-for="Input.RememberLogin" /> Remember me</label>
    <button name="Input.Button" value="login">Login</button>
    <button name="Input.Button" value="cancel">Cancel</button>
</form>
```

Anti-forgery tokens are automatic for Razor Pages forms. Always redirect only to URLs that are a valid authorization context or local.
