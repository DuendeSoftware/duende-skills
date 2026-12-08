# Home Realm Discovery

## Program.cs

```csharp
builder.Services.AddIdentityServer(options =>
    {
        options.UserInteraction.LoginUrl = "/Account/Login";
    })
    .AddInMemoryClients(new List<Client>
    {
        new Client { ClientId = "web.app", /* ... unchanged ... */ },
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
            // only Google and local login for this client
            IdentityProviderRestrictions = { "Google", IdentityServerConstants.LocalIdentityProvider }
        }
    })
    // ...

builder.Services.AddAuthentication()
    .AddOpenIdConnect("AAD", "Contoso (Azure AD)", o =>
    {
        o.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        o.SignOutScheme = IdentityServerConstants.SignoutScheme;
        o.Authority = "https://login.microsoftonline.com/<contoso-tenant-id>/v2.0";
        o.ClientId = builder.Configuration["AAD:ClientId"];
        o.ClientSecret = builder.Configuration["AAD:ClientSecret"];
        o.ResponseType = "code";
        o.CallbackPath = "/signin-aad";
        o.MapInboundClaims = false;
    })
    .AddGoogle("Google", "Google", o =>
    {
        o.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        o.ClientId = builder.Configuration["Google:ClientId"]!;
        o.ClientSecret = builder.Configuration["Google:ClientSecret"]!;
    });
```

(`Microsoft.AspNetCore.Authentication.Google` package needed for `AddGoogle`.)

## Pages/Account/Login.cshtml.cs

```csharp
public class LoginModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    private readonly IAuthenticationSchemeProvider _schemes;
    private readonly TestUserStore _users;

    public LoginModel(IIdentityServerInteractionService interaction,
        IAuthenticationSchemeProvider schemes, TestUserStore users)
    {
        _interaction = interaction; _schemes = schemes; _users = users;
    }

    [BindProperty] public string? ReturnUrl { get; set; }
    [BindProperty] public string? Email { get; set; }
    [BindProperty] public string? Password { get; set; }
    public bool ShowPassword { get; set; }
    public List<string> VisibleProviders { get; set; } = new();
    public bool LocalEnabled { get; set; } = true;

    private static readonly Dictionary<string, string> DomainToIdp = new(StringComparer.OrdinalIgnoreCase)
    {
        ["contoso.com"] = "AAD"
    };

    public async Task<IActionResult> OnGet(string? returnUrl)
    {
        ReturnUrl = returnUrl;
        var context = await _interaction.GetAuthorizationContextAsync(returnUrl);

        // 1) acr_values=idp:XXX hint -> skip UI.
        // IdentityServer already dropped the hint if the client's IdentityProviderRestrictions disallow it.
        if (context?.IdP != null)
        {
            if (context.IdP == IdentityServerConstants.LocalIdentityProvider)
            {
                // idp:local -> only show local login form
                ShowPassword = true;
                Email = context.LoginHint;
                return Page();
            }

            if (await _schemes.GetSchemeAsync(context.IdP) != null)
                return RedirectToExternal(context.IdP, returnUrl);
        }

        await BuildProviders(context);
        Email = context?.LoginHint;
        return Page();
    }

    // 2) email-first HRD
    public async Task<IActionResult> OnPostEmail()
    {
        var context = await _interaction.GetAuthorizationContextAsync(ReturnUrl);
        var domain = Email?.Split('@').LastOrDefault();

        if (domain != null && DomainToIdp.TryGetValue(domain, out var idp) && IsAllowed(context, idp))
            return RedirectToExternal(idp, ReturnUrl);

        // consumer users: offer Google or local password
        ShowPassword = IsAllowed(context, IdentityServerConstants.LocalIdentityProvider);
        await BuildProviders(context);
        VisibleProviders.Remove("AAD");
        return Page();
    }

    public async Task<IActionResult> OnPostLocal()
    {
        var context = await _interaction.GetAuthorizationContextAsync(ReturnUrl);
        if (!IsAllowed(context, IdentityServerConstants.LocalIdentityProvider)) return Forbid();

        if (_users.ValidateCredentials(Email, Password))
        {
            var user = _users.FindByUsername(Email);
            await HttpContext.SignInAsync(new IdentityServerUser(user.SubjectId)
            {
                DisplayName = user.Username,
                IdentityProvider = IdentityServerConstants.LocalIdentityProvider
            });

            if (context != null || await _interaction.IsValidReturnUrl(ReturnUrl)) return Redirect(ReturnUrl!);
            return Redirect(Url.IsLocalUrl(ReturnUrl) ? ReturnUrl! : "~/");
        }

        ModelState.AddModelError("", "Invalid credentials");
        ShowPassword = true;
        await BuildProviders(context);
        return Page();
    }

    private static bool IsAllowed(AuthorizationRequest? ctx, string idp) =>
        ctx?.Client.IdentityProviderRestrictions is not { Count: > 0 } r || r.Contains(idp);

    private async Task BuildProviders(AuthorizationRequest? context)
    {
        var all = (await _schemes.GetAllSchemesAsync())
            .Where(s => s.DisplayName != null)
            .Select(s => s.Name);
        // (for dynamic providers, also query IIdentityProviderStore.GetAllSchemeNamesAsync())
        VisibleProviders = all.Where(p => IsAllowed(context, p)).ToList();
        LocalEnabled = IsAllowed(context, IdentityServerConstants.LocalIdentityProvider);
    }

    private IActionResult RedirectToExternal(string scheme, string? returnUrl) =>
        RedirectToPage("/ExternalLogin/Challenge", new { scheme, returnUrl });
}
```

The `/ExternalLogin/Challenge` page validates `returnUrl`, puts `scheme` + `returnUrl` into `AuthenticationProperties.Items`, and calls `Challenge(props, scheme)`; the callback reads the external cookie, maps/provisions the user, signs in with `IdentityProvider = scheme`, deletes the external cookie and redirects to `returnUrl`.

## View sketch

```html
<form method="post" asp-page-handler="Email">
  <input type="hidden" asp-for="ReturnUrl" />
  <input asp-for="Email" type="email" placeholder="you@example.com" />
  <button>Next</button>
</form>
@if (Model.ShowPassword) { /* password form posting to handler "Local" */ }
@foreach (var p in Model.VisibleProviders) {
  <a asp-page="/ExternalLogin/Challenge" asp-route-scheme="@p" asp-route-returnUrl="@Model.ReturnUrl">@p</a>
}
```

## How it behaves

| Request | Result |
|---|---|
| `acr_values=idp:AAD` from web.app | redirect straight to AAD |
| `acr_values=idp:AAD` from spa.app | hint is dropped by IdentityServer (restriction) → `context.IdP` null → normal HRD UI without AAD |
| `acr_values=idp:local` | local form only |
| email `bob@contoso.com` (web.app) | auto-routed to AAD |
| other email | Google button + local password |

Note: IdentityServer does not itself redirect to the hinted provider or verify the scheme exists — that's why the login page checks `IAuthenticationSchemeProvider.GetSchemeAsync`. Also enforce restrictions server-side (as in `IsAllowed`), not just by hiding buttons.

Clients send the hint via `OnRedirectToIdentityProvider`: `ctx.ProtocolMessage.AcrValues = "idp:Google";`.
