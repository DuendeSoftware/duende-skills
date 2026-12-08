# Azure AD ("AAD") as external provider

## Program.cs

```csharp
builder.Services.AddIdentityServer(options =>
    {
        options.UserInteraction.LoginUrl = "/Account/Login";
    })
    /* clients, resources, test users ... */;

builder.Services.AddAuthentication()
    .AddOpenIdConnect("AAD", "Corporate Login", options =>
    {
        options.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        options.SignOutScheme = IdentityServerConstants.SignoutScheme;

        options.Authority = "https://login.microsoftonline.com/<tenant-id>/v2.0";
        options.ClientId = builder.Configuration["AAD:ClientId"];
        options.ClientSecret = builder.Configuration["AAD:ClientSecret"];
        options.ResponseType = "code";
        options.UsePkce = true;
        options.CallbackPath = "/signin-aad";
        options.Scope.Add("profile");
        options.Scope.Add("email");
        options.MapInboundClaims = false;
        options.GetClaimsFromUserInfoEndpoint = true;
        options.TokenValidationParameters.NameClaimType = "name";
    });

// optional, if the state makes the URL too long:
// builder.Services.AddOidcStateDataFormatterCache("AAD");
```

(If you use ASP.NET Identity, `SignOutScheme` would be `IdentityConstants.ApplicationScheme`.)

## Challenge – Pages/ExternalLogin/Challenge.cshtml.cs

```csharp
[AllowAnonymous]
public class ChallengeModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    public ChallengeModel(IIdentityServerInteractionService interaction) => _interaction = interaction;

    public IActionResult OnGet(string scheme, string? returnUrl)
    {
        if (string.IsNullOrEmpty(returnUrl)) returnUrl = "~/";

        // Open-redirect protection
        if (!Url.IsLocalUrl(returnUrl) && !_interaction.IsValidReturnUrl(returnUrl).GetAwaiter().GetResult())
            throw new ArgumentException("invalid return URL");

        var props = new AuthenticationProperties
        {
            RedirectUri = Url.Page("/ExternalLogin/Callback"),
            Items =
            {
                { "scheme", scheme },        // "AAD"
                { "returnUrl", returnUrl }
            }
        };
        return Challenge(props, scheme);
    }
}
```

Login page button: `<a asp-page="/ExternalLogin/Challenge" asp-route-scheme="AAD" asp-route-returnUrl="@Model.Input.ReturnUrl">Corporate Login</a>`.

## Callback – Pages/ExternalLogin/Callback.cshtml.cs

```csharp
[AllowAnonymous]
public class CallbackModel : PageModel
{
    private readonly TestUserStore _users;
    private readonly IIdentityServerInteractionService _interaction;

    public CallbackModel(TestUserStore users, IIdentityServerInteractionService interaction)
    {
        _users = users;
        _interaction = interaction;
    }

    public async Task<IActionResult> OnGet()
    {
        // 1. read the temporary external cookie
        var result = await HttpContext.AuthenticateAsync(
            IdentityServerConstants.ExternalCookieAuthenticationScheme);
        if (result?.Succeeded != true)
            throw new InvalidOperationException($"External authentication error: {result?.Failure}");

        var externalUser = result.Principal!;
        var userIdClaim = externalUser.FindFirst("sub")
                          ?? externalUser.FindFirst("oid")
                          ?? externalUser.FindFirst(ClaimTypes.NameIdentifier)
                          ?? throw new InvalidOperationException("Unknown userid");

        var provider = result.Properties!.Items["scheme"]!;           // "AAD"
        var providerUserId = userIdClaim.Value;
        var returnUrl = result.Properties.Items["returnUrl"] ?? "~/";

        // 2. find or provision local user (external sub is provider-specific; map it)
        var user = _users.FindByExternalProvider(provider, providerUserId)
                   ?? _users.AutoProvisionUser(provider, providerUserId,
                        externalUser.Claims.Where(c => c.Type is "name" or "email" or "given_name" or "family_name").ToList());

        // keep sid / id_token for federated sign-out
        var localClaims = new List<Claim>();
        var sid = externalUser.FindFirst("sid");
        if (sid != null) localClaims.Add(new Claim("sid", sid.Value));
        var localProps = new AuthenticationProperties();
        var idToken = result.Properties.GetTokenValue("id_token");
        if (idToken != null)
            localProps.StoreTokens(new[] { new AuthenticationToken { Name = "id_token", Value = idToken } });

        // 3. establish IdentityServer session, recording the external IdP
        var isUser = new IdentityServerUser(user.SubjectId)
        {
            DisplayName = user.Username,
            IdentityProvider = provider,
            AdditionalClaims = localClaims
        };
        await HttpContext.SignInAsync(isUser, localProps);

        // 4. delete the temporary external cookie
        await HttpContext.SignOutAsync(IdentityServerConstants.ExternalCookieAuthenticationScheme);

        // 5. back to the authorize endpoint (validated)
        if (await _interaction.IsValidReturnUrl(returnUrl) || Url.IsLocalUrl(returnUrl))
            return Redirect(returnUrl);
        return Redirect("~/");
    }
}
```

Notes:
- `SignInScheme = ExternalCookieAuthenticationScheme` makes the OIDC handler write the external result to a temporary cookie instead of the main session.
- The `returnUrl` travels in `AuthenticationProperties.Items`, so it survives the round trip.
- The AAD `sub`/`oid` is only unique per provider — always map it to a local `SubjectId`.
- Always sign out of the external cookie after processing.
