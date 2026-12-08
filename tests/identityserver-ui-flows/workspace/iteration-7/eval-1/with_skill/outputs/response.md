# Login page (Razor Pages) for IdentityServer

## Program.cs

```csharp
builder.Services.AddIdentityServer(options =>
    {
        options.UserInteraction.LoginUrl = "/Account/Login";
    })
    // ... clients, resources, test users as before
```

`AddTestUsers(...)` registers `TestUserStore` in DI. Also add `app.UseAuthentication()` is not required (`UseIdentityServer` adds it), keep `app.UseIdentityServer()` before `UseAuthorization()`.

## Pages/Account/Login.cshtml.cs

```csharp
using System.ComponentModel.DataAnnotations;
using Duende.IdentityServer;
using Duende.IdentityServer.Services;
using Duende.IdentityServer.Test;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;

namespace IdentityServer.Pages.Account;

public class LoginModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    private readonly TestUserStore _users;

    public LoginModel(IIdentityServerInteractionService interaction, TestUserStore users)
    {
        _interaction = interaction;
        _users = users;
    }

    [BindProperty] public InputModel Input { get; set; } = new();
    public string? ClientName { get; set; }

    public class InputModel
    {
        [Required] public string Username { get; set; } = "";
        [Required] public string Password { get; set; } = "";
        public string? ReturnUrl { get; set; }
        public string? Button { get; set; }
    }

    public async Task<IActionResult> OnGet(string? returnUrl)
    {
        Input.ReturnUrl = returnUrl;
        // Never parse returnUrl yourself - ask the interaction service
        var context = await _interaction.GetAuthorizationContextAsync(returnUrl);
        Input.Username = context?.LoginHint ?? "";
        ClientName = context?.Client.ClientName ?? context?.Client.ClientId;
        return Page();
    }

    public async Task<IActionResult> OnPost()
    {
        var context = await _interaction.GetAuthorizationContextAsync(Input.ReturnUrl);

        if (Input.Button == "cancel")
        {
            if (context != null)
            {
                await _interaction.DenyAuthorizationAsync(context, AuthorizationError.AccessDenied);
                return Redirect(Input.ReturnUrl!); // validated: context != null
            }
            return Redirect("~/");
        }

        if (ModelState.IsValid && _users.ValidateCredentials(Input.Username, Input.Password))
        {
            var user = _users.FindByUsername(Input.Username);

            var isUser = new IdentityServerUser(user.SubjectId)
            {
                DisplayName = user.Username,
                AuthenticationMethods = { "pwd" },
                IdentityProvider = IdentityServerConstants.LocalIdentityProvider
            };
            await HttpContext.SignInAsync(isUser);

            // Open-redirect protection
            if (context != null || await _interaction.IsValidReturnUrl(Input.ReturnUrl))
            {
                return Redirect(Input.ReturnUrl!);
            }
            if (Url.IsLocalUrl(Input.ReturnUrl))
            {
                return LocalRedirect(Input.ReturnUrl!);
            }
            if (string.IsNullOrEmpty(Input.ReturnUrl))
            {
                return Redirect("~/");
            }
            throw new InvalidOperationException("Invalid return URL");
        }

        ModelState.AddModelError(string.Empty, "Invalid username or password");
        ClientName = context?.Client.ClientName ?? context?.Client.ClientId;
        return Page();
    }
}
```

## Pages/Account/Login.cshtml

```html
@page
@model IdentityServer.Pages.Account.LoginModel

<h1>Login</h1>
@if (Model.ClientName != null)
{
    <p>Sign in to continue to <strong>@Model.ClientName</strong></p>
}

<div asp-validation-summary="ModelOnly" class="text-danger"></div>
<form method="post">
    <input type="hidden" asp-for="Input.ReturnUrl" />
    <label asp-for="Input.Username"></label>
    <input asp-for="Input.Username" autofocus />
    <label asp-for="Input.Password"></label>
    <input asp-for="Input.Password" type="password" />
    <button name="Input.Button" value="login">Login</button>
    <button name="Input.Button" value="cancel" formnovalidate>Cancel</button>
</form>
```

Key points:
- `GetAuthorizationContextAsync(returnUrl)` gives the `Client`, `LoginHint`, `IdP`, `AcrValues`, etc.; never parse `returnUrl` manually.
- `IdentityServerUser` produces the `sub` (required), `name`, `amr`, `idp`, `auth_time` session claims.
- The `returnUrl` is kept in a hidden field across post-backs and only followed if the context is non-null / `IsValidReturnUrl` / `Url.IsLocalUrl` succeeds — otherwise it's an open redirect.
- Redirecting to `returnUrl` re-issues the authorize request so IdentityServer completes the protocol.
