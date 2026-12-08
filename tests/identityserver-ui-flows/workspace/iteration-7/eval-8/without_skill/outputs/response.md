# Self-service registration via `prompt=create`

## IdentityServer host (Program.cs)

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.UserInteraction.LoginUrl = "/Account/Login";
    options.UserInteraction.CreateAccountUrl = "/Account/Register";
    options.UserInteraction.CreateAccountReturnUrlParameter = "returnUrl";
    // Setting CreateAccountUrl makes discovery advertise "create" in prompt_values_supported
})
```

Check `/.well-known/openid-configuration` → `"prompt_values_supported": ["none","login","consent","select_account","create"]`.

## Client (ASP.NET Core)

```csharp
// Register endpoint in the client app
app.MapGet("/register", () => Results.Challenge(
    new AuthenticationProperties
    {
        RedirectUri = "/",
        Parameters = { ["prompt"] = "create" }
    },
    new[] { OpenIdConnectDefaults.AuthenticationScheme }));
```

Or in `OnRedirectToIdentityProvider`: `ctx.ProtocolMessage.Prompt = "create";` when a flag is present in `ctx.Properties.Items`.

## Register page handler

```csharp
[AllowAnonymous]
public class RegisterModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    private readonly UserManager<ApplicationUser> _userManager;
    private readonly IEmailSender _email;

    public RegisterModel(IIdentityServerInteractionService i, UserManager<ApplicationUser> um, IEmailSender e)
    { _interaction = i; _userManager = um; _email = e; }

    [BindProperty] public InputModel Input { get; set; } = new();
    public string? ClientName { get; set; }
    public class InputModel
    {
        [Required, EmailAddress] public string Email { get; set; } = "";
        [Required, DataType(DataType.Password)] public string Password { get; set; } = "";
        public string? ReturnUrl { get; set; }
    }

    public async Task<IActionResult> OnGet(string? returnUrl)
    {
        Input.ReturnUrl = returnUrl;
        var ctx = await _interaction.GetAuthorizationContextAsync(returnUrl);
        ClientName = ctx?.Client.ClientName;
        Input.Email = ctx?.LoginHint ?? "";
        return Page();
    }

    public async Task<IActionResult> OnPost()
    {
        // resolve context safely; null => not a valid authorize request
        var ctx = await _interaction.GetAuthorizationContextAsync(Input.ReturnUrl);
        if (!ModelState.IsValid) return Page();

        var user = new ApplicationUser { UserName = Input.Email, Email = Input.Email };
        var result = await _userManager.CreateAsync(user, Input.Password);
        if (!result.Succeeded)
        {
            foreach (var e in result.Errors) ModelState.AddModelError("", e.Description);
            return Page();
        }

        var token = await _userManager.GenerateEmailConfirmationTokenAsync(user);
        var safeReturn = ctx != null || Url.IsLocalUrl(Input.ReturnUrl) ? Input.ReturnUrl : null;
        var link = Url.Page("/Account/ConfirmEmail", null,
            new { userId = user.Id, token, returnUrl = safeReturn }, Request.Scheme);
        await _email.SendEmailAsync(user.Email, "Confirm your account", $"<a href=\"{HtmlEncoder.Default.Encode(link!)}\">Confirm</a>");

        // Do NOT sign in yet
        return RedirectToPage("/Account/RegisterConfirmation");
    }
}
```

## ConfirmEmail page — sign in only after confirmation

```csharp
public async Task<IActionResult> OnGet(string userId, string token, string? returnUrl)
{
    var user = await _userManager.FindByIdAsync(userId);
    if (user == null) return NotFound();
    var result = await _userManager.ConfirmEmailAsync(user, token);
    if (!result.Succeeded) return RedirectToPage("/Home/Error/Index");

    await HttpContext.SignInAsync(new IdentityServerUser(user.Id)
    {
        DisplayName = user.UserName,
        IdentityProvider = IdentityServerConstants.LocalIdentityProvider,
        AuthenticationTime = DateTime.UtcNow
    });

    var ctx = await _interaction.GetAuthorizationContextAsync(returnUrl);
    if (ctx != null) return Redirect(returnUrl!);           // back to /connect/authorize/callback
    if (Url.IsLocalUrl(returnUrl)) return Redirect(returnUrl!);
    return Redirect("~/");
}
```

Also set `options.SignIn.RequireConfirmedEmail = true` in ASP.NET Identity so the login page can't bypass confirmation. Note the authorization request may expire if the user takes long to confirm; in that case fall back to `~/` and let the client start a fresh sign-in.
