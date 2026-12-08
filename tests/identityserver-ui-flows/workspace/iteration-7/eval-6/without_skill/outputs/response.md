# Home Realm Discovery

## Program.cs

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.UserInteraction.LoginUrl = "/Account/Login";
})
.AddInMemoryClients(new List<Client>
{
    // web.app unchanged
    new Client
    {
        ClientId = "spa.app",
        ClientName = "SPA Application",
        AllowedGrantTypes = GrantTypes.Code,
        RequirePkce = true,
        RequireClientSecret = false,
        RedirectUris = { "https://spa.example.com/callback" },
        PostLogoutRedirectUris = { "https://spa.example.com" },
        AllowedScopes = { "openid", "profile", "api1" },
        RequireConsent = false,
        EnableLocalLogin = true,
        IdentityProviderRestrictions = { "Google" } // only Google externally; local still allowed via EnableLocalLogin
    }
})
// ...

builder.Services.AddAuthentication()
    .AddOpenIdConnect("AAD", "Contoso (Azure AD)", o =>
    {
        o.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        o.Authority = "https://login.microsoftonline.com/{tenant}/v2.0";
        o.ClientId = "...";
        o.ClientSecret = "...";
        o.ResponseType = "code";
    })
    .AddGoogle("Google", "Google", o =>
    {
        o.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        o.ClientId = "...";
        o.ClientSecret = "...";
    });
```

## Pages/Account/Login.cshtml.cs

```csharp
public class LoginModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    private readonly IAuthenticationSchemeProvider _schemes;
    private readonly TestUserStore _users;

    private static readonly Dictionary<string, string> DomainToIdp = new(StringComparer.OrdinalIgnoreCase)
    {
        ["contoso.com"] = "AAD"
    };

    public LoginModel(IIdentityServerInteractionService i, IAuthenticationSchemeProvider s, TestUserStore u)
    { _interaction = i; _schemes = s; _users = u; }

    [BindProperty] public string? ReturnUrl { get; set; }
    [BindProperty] public string? Email { get; set; }
    [BindProperty] public string? Password { get; set; }
    public bool ShowPassword { get; set; }
    public bool EnableLocalLogin { get; set; } = true;
    public List<(string Scheme, string Display)> Providers { get; set; } = new();

    public async Task<IActionResult> OnGet(string? returnUrl)
    {
        ReturnUrl = returnUrl;
        var context = await _interaction.GetAuthorizationContextAsync(returnUrl);

        // 1) acr_values=idp:XYZ -> skip UI
        if (context?.IdP != null)
        {
            if (context.IdP == IdentityServerConstants.LocalIdentityProvider)
            {
                ShowPassword = true;
                await BuildProviders(context);
                Providers.Clear();
                return Page();
            }
            if (await IsAllowed(context, context.IdP))
                return Challenge(context.IdP, returnUrl);
        }

        Email = context?.LoginHint;
        await BuildProviders(context);
        return Page();
    }

    // 2) user submitted email -> route by domain
    public async Task<IActionResult> OnPostEmail()
    {
        var context = await _interaction.GetAuthorizationContextAsync(ReturnUrl);
        await BuildProviders(context);
        var domain = Email?.Split('@').LastOrDefault();

        if (domain != null && DomainToIdp.TryGetValue(domain, out var idp) && await IsAllowed(context, idp))
            return Challenge(idp, ReturnUrl);

        ShowPassword = EnableLocalLogin; // consumer / local user
        return Page();
    }

    public IActionResult OnPostExternal(string scheme) => Challenge(scheme, ReturnUrl);

    public async Task<IActionResult> OnPostLocal()
    {
        var context = await _interaction.GetAuthorizationContextAsync(ReturnUrl);
        if (_users.ValidateCredentials(Email!, Password!))
        {
            var u = _users.FindByUsername(Email!);
            await HttpContext.SignInAsync(new IdentityServerUser(u.SubjectId) { DisplayName = u.Username });
            if (context != null || Url.IsLocalUrl(ReturnUrl)) return Redirect(ReturnUrl ?? "~/");
            return Redirect("~/");
        }
        ModelState.AddModelError("", "Invalid credentials");
        ShowPassword = true;
        await BuildProviders(context);
        return Page();
    }

    private IActionResult Challenge(string scheme, string? returnUrl)
    {
        if (!string.IsNullOrEmpty(returnUrl) && !Url.IsLocalUrl(returnUrl) && !_interaction.IsValidReturnUrl(returnUrl))
            throw new InvalidOperationException("invalid return URL");
        var props = new AuthenticationProperties
        {
            RedirectUri = Url.Page("/ExternalLogin/Callback"),
            Items = { ["returnUrl"] = returnUrl ?? "~/", ["scheme"] = scheme }
        };
        return base.Challenge(props, scheme);
    }

    private async Task<bool> IsAllowed(AuthorizationRequest? ctx, string scheme)
    {
        if (await _schemes.GetSchemeAsync(scheme) == null) return false;
        var restrictions = ctx?.Client.IdentityProviderRestrictions;
        return restrictions == null || !restrictions.Any() || restrictions.Contains(scheme);
    }

    private async Task BuildProviders(AuthorizationRequest? ctx)
    {
        var all = (await _schemes.GetAllSchemesAsync())
            .Where(s => s.DisplayName != null)
            .Select(s => (s.Name, s.DisplayName!));
        var restrictions = ctx?.Client.IdentityProviderRestrictions;
        if (restrictions != null && restrictions.Any())
            all = all.Where(p => restrictions.Contains(p.Name));
        Providers = all.ToList();
        EnableLocalLogin = ctx?.Client.EnableLocalLogin ?? true;
    }
}
```

For `spa.app` the AAD button is hidden and a `@contoso.com` email (or `idp:AAD` hint) is not routed to AAD; the user gets Google + local login. IdentityServer itself also enforces `IdentityProviderRestrictions` when issuing tokens, so this is defense in depth.

## Login.cshtml (outline)

```cshtml
<form method="post" asp-page-handler="Email">
  <input type="hidden" asp-for="ReturnUrl" />
  <input asp-for="Email" type="email" placeholder="you@example.com" />
  @if (Model.ShowPassword) { <input asp-for="Password" type="password" />
     <button asp-page-handler="Local">Sign in</button> }
  else { <button>Next</button> }
</form>
@foreach (var p in Model.Providers) {
  <form method="post" asp-page-handler="External">
    <input type="hidden" asp-for="ReturnUrl" />
    <button name="scheme" value="@p.Scheme">@p.Display</button>
  </form>
}
```
