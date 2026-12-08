# Self-service registration with `prompt=create`

## Host – Program.cs

```csharp
builder.Services.AddIdentityServer(options =>
    {
        options.UserInteraction.LoginUrl = "/Account/Login";
        // Enables prompt=create and advertises "create" in prompt_values_supported
        options.UserInteraction.CreateAccountUrl = "/Account/Register";
    })
```

Without `CreateAccountUrl`, `prompt=create` is ignored and not advertised in discovery. `prompt=create` must be the only prompt value (not combined with `login`, `consent`, `select_account`, `none`).

## Client – kicking off registration

```csharp
app.MapGet("/register", () => Results.Challenge(
    new OpenIdConnectChallengeProperties { Prompt = "create", RedirectUri = "/" },
    ["oidc"]));
```

IdentityServer then sends the browser to `/Account/Register?returnUrl=...` instead of the login page.

## Host – Pages/Account/Register.cshtml.cs

```csharp
[AllowAnonymous]
public class RegisterModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    private readonly IUserRepository _users;        // your persistent store
    private readonly IEmailSender _email;

    public RegisterModel(IIdentityServerInteractionService interaction, IUserRepository users, IEmailSender email)
    {
        _interaction = interaction; _users = users; _email = email;
    }

    [BindProperty] public InputModel Input { get; set; } = new();
    public class InputModel
    {
        [Required, EmailAddress] public string Email { get; set; } = "";
        [Required, MinLength(12)] public string Password { get; set; } = "";
        public string? ReturnUrl { get; set; }
    }

    public async Task<IActionResult> OnGet(string? returnUrl, CancellationToken ct)
    {
        var context = await _interaction.GetAuthorizationContextAsync(returnUrl, ct);
        if (context is null) return Redirect("~/");   // invalid returnUrl
        Input.ReturnUrl = returnUrl;
        Input.Email = context.LoginHint ?? "";
        return Page();
    }

    public async Task<IActionResult> OnPost(CancellationToken ct)
    {
        // null => invalid/unknown returnUrl: never trust it (open redirect)
        var context = await _interaction.GetAuthorizationContextAsync(Input.ReturnUrl, ct);
        if (context is null) return Redirect("~/");

        if (!ModelState.IsValid) return Page();

        // create + persist user, NOT signed in yet
        var user = await _users.CreateAsync(Input.Email, Input.Password, emailConfirmed: false, ct);

        var token = await _users.CreateEmailConfirmationTokenAsync(user, ct);
        var link = Url.Page("/Account/ConfirmEmail", null,
            new { userId = user.SubjectId, token, returnUrl = Input.ReturnUrl }, Request.Scheme);
        await _email.SendAsync(Input.Email, "Confirm your account", $"<a href=\"{link}\">Confirm</a>");

        return RedirectToPage("/Account/CheckEmail");
    }
}
```

## Host – Pages/Account/ConfirmEmail.cshtml.cs (sign-in happens here)

```csharp
[AllowAnonymous]
public class ConfirmEmailModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    private readonly IUserRepository _users;
    public ConfirmEmailModel(IIdentityServerInteractionService interaction, IUserRepository users)
    {
        _interaction = interaction; _users = users;
    }

    public async Task<IActionResult> OnGet(string userId, string token, string? returnUrl, CancellationToken ct)
    {
        var user = await _users.FindBySubjectIdAsync(userId, ct);
        if (user is null || !await _users.ConfirmEmailAsync(user, token, ct))
            return RedirectToPage("/Account/ConfirmEmailFailed");

        // Only now establish the session
        await HttpContext.SignInAsync(new IdentityServerUser(user.SubjectId)
        {
            DisplayName = user.Email,
            AuthenticationMethods = { "pwd" }
        });

        // Resume the original authorize request if still valid
        var context = await _interaction.GetAuthorizationContextAsync(returnUrl, ct);
        if (context is not null) return Redirect(returnUrl!);

        return Redirect("~/");
    }
}
```

Notes:
- `GetAuthorizationContextAsync` returning `null` signals an invalid `returnUrl` → redirect home instead.
- Session is established only after email confirmation (same applies to approval/MFA), never on form submit.
- The confirmation link may be opened later or on another device; if the authorization request is no longer valid, fall back to `~/` (the user can sign in normally).
- Redirecting to `returnUrl` re-runs the authorize request, which then issues the code to the client.
