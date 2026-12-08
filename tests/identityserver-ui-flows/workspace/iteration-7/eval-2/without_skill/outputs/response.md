# Azure AD as external IdP

## Program.cs

```csharp
using Microsoft.AspNetCore.Authentication.OpenIdConnect;

builder.Services.AddIdentityServer(options =>
{
    options.UserInteraction.LoginUrl = "/Account/Login";
})
// ... existing config

builder.Services.AddAuthentication()
    .AddOpenIdConnect("AAD", "Corporate Login", options =>
    {
        options.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        options.SignOutScheme = IdentityServerConstants.SignoutScheme;

        options.Authority = "https://login.microsoftonline.com/{tenantId}/v2.0";
        options.ClientId = builder.Configuration["AAD:ClientId"];
        options.ClientSecret = builder.Configuration["AAD:ClientSecret"];
        options.ResponseType = "code";
        options.UsePkce = true;
        options.CallbackPath = "/signin-aad";
        options.SignedOutCallbackPath = "/signout-callback-aad";
        options.Scope.Add("email");
        options.MapInboundClaims = false;
        options.GetClaimsFromUserInfoEndpoint = true;
        options.TokenValidationParameters.NameClaimType = "name";
    });
```

## Pages/ExternalLogin/Challenge.cshtml.cs

```csharp
[AllowAnonymous]
public class Challenge : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    public Challenge(IIdentityServerInteractionService interaction) => _interaction = interaction;

    public IActionResult OnGet(string scheme, string? returnUrl)
    {
        if (string.IsNullOrEmpty(returnUrl)) returnUrl = "~/";
        if (!Url.IsLocalUrl(returnUrl) && !_interaction.IsValidReturnUrl(returnUrl))
            throw new ArgumentException("invalid return URL");

        var props = new AuthenticationProperties
        {
            RedirectUri = Url.Page("/ExternalLogin/Callback"),
            Items =
            {
                { "returnUrl", returnUrl },
                { "scheme", scheme } // "AAD"
            }
        };
        return Challenge(props, scheme);
    }
}
```

Login page button: `<a asp-page="/ExternalLogin/Challenge" asp-route-scheme="AAD" asp-route-returnUrl="@Model.Input.ReturnUrl">Corporate Login</a>`.

## Pages/ExternalLogin/Callback.cshtml.cs

```csharp
[AllowAnonymous]
public class Callback : PageModel
{
    private readonly TestUserStore _users;
    private readonly IIdentityServerInteractionService _interaction;
    private readonly IEventService _events;

    public Callback(TestUserStore users, IIdentityServerInteractionService interaction, IEventService events)
    { _users = users; _interaction = interaction; _events = events; }

    public async Task<IActionResult> OnGet()
    {
        var result = await HttpContext.AuthenticateAsync(IdentityServerConstants.ExternalCookieAuthenticationScheme);
        if (result?.Succeeded != true)
            throw new InvalidOperationException($"External authentication error: {result?.Failure}");

        var externalUser = result.Principal!;
        var userIdClaim = externalUser.FindFirst("oid") // stable AAD object id
                          ?? externalUser.FindFirst("sub")
                          ?? throw new InvalidOperationException("Unknown userid");

        var provider = result.Properties!.Items["scheme"]!;
        var providerUserId = userIdClaim.Value;

        var user = _users.FindByExternalProvider(provider, providerUserId)
                   ?? _users.AutoProvisionUser(provider, providerUserId, externalUser.Claims.ToList());

        var additionalClaims = new List<Claim>();
        var sid = externalUser.FindFirst(JwtClaimTypes.SessionId);
        if (sid != null) additionalClaims.Add(new Claim(JwtClaimTypes.SessionId, sid.Value));

        var localProps = new AuthenticationProperties();
        var idToken = result.Properties.GetTokenValue("id_token");
        if (idToken != null)
            localProps.StoreTokens(new[] { new AuthenticationToken { Name = "id_token", Value = idToken } });

        var isuser = new IdentityServerUser(user.SubjectId)
        {
            DisplayName = user.Username,
            IdentityProvider = provider, // records "AAD" as idp claim
            AdditionalClaims = additionalClaims
        };
        await HttpContext.SignInAsync(isuser, localProps);

        // clean up external cookie
        await HttpContext.SignOutAsync(IdentityServerConstants.ExternalCookieAuthenticationScheme);

        var returnUrl = result.Properties.Items["returnUrl"] ?? "~/";
        var context = await _interaction.GetAuthorizationContextAsync(returnUrl);
        await _events.RaiseAsync(new UserLoginSuccessEvent(provider, providerUserId, user.SubjectId, user.Username, true, context?.Client.ClientId));

        if (context != null || Url.IsLocalUrl(returnUrl))
            return Redirect(returnUrl);
        return Redirect("~/");
    }
}
```

Replace `TestUserStore` provisioning with your real user store (e.g. ASP.NET Identity `UserManager` + `AddLoginAsync`) in production.
