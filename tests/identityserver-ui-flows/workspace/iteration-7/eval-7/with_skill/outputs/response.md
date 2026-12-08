# Fixing long state and lost returnUrl for `corporate-idp`

## 1. State too long → server-side state

The OIDC handler serializes `AuthenticationProperties` (including your `returnUrl`, which itself contains the whole authorize request) into the `state` parameter. Store it in `IDistributedCache` instead, so only a short key goes over the wire:

```csharp
builder.Services.AddDistributedMemoryCache(); // use Redis/SQL in multi-instance deployments

builder.Services.AddAuthentication()
    .AddOpenIdConnect("corporate-idp", "Corporate Login", options =>
    {
        options.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        options.SignOutScheme = IdentityServerConstants.SignoutScheme;
        options.Authority = builder.Configuration["CorporateIdp:Authority"];
        options.ClientId = builder.Configuration["CorporateIdp:ClientId"];
        options.ClientSecret = builder.Configuration["CorporateIdp:ClientSecret"];
        options.ResponseType = "code";
        options.CallbackPath = "/signin-corporate";
        options.MapInboundClaims = false;
    });

// IdentityServer-provided state formatter backed by IDistributedCache
builder.Services.AddOidcStateDataFormatterCache("corporate-idp");
```

(With multiple servers, the cache must be shared, otherwise the callback can land on a node that doesn't have the state.)

Also set the login URL explicitly:

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.UserInteraction.LoginUrl = "/Account/Login";
})
```

## 2. Preserve returnUrl end-to-end

The returnUrl must flow: authorize → Login page (`?returnUrl=`) → hidden field / link → Challenge → `AuthenticationProperties.Items["returnUrl"]` → Callback → `Redirect(returnUrl)`. The common bug is using `RedirectUri = returnUrl` or not storing it in `Items`, or defaulting to `~/` in the callback.

### Login page link

```html
<a asp-page="/ExternalLogin/Challenge"
   asp-route-scheme="corporate-idp"
   asp-route-returnUrl="@Model.Input.ReturnUrl">Corporate Login</a>
```

### Pages/ExternalLogin/Challenge.cshtml.cs

```csharp
[AllowAnonymous]
public class ChallengeModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    public ChallengeModel(IIdentityServerInteractionService interaction) => _interaction = interaction;

    public async Task<IActionResult> OnGet(string scheme, string? returnUrl)
    {
        if (string.IsNullOrEmpty(returnUrl)) returnUrl = "~/";

        if (!Url.IsLocalUrl(returnUrl) && !await _interaction.IsValidReturnUrl(returnUrl))
            throw new ArgumentException("invalid return URL");

        var props = new AuthenticationProperties
        {
            // where the OIDC handler sends the browser after /signin-corporate
            RedirectUri = Url.Page("/ExternalLogin/Callback"),
            Items =
            {
                { "scheme", scheme },
                { "returnUrl", returnUrl }   // survives the round trip (in cached state)
            }
        };
        return Challenge(props, scheme);
    }
}
```

### Pages/ExternalLogin/Callback.cshtml.cs

```csharp
[AllowAnonymous]
public class CallbackModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    private readonly TestUserStore _users;

    public CallbackModel(IIdentityServerInteractionService interaction, TestUserStore users)
    {
        _interaction = interaction; _users = users;
    }

    public async Task<IActionResult> OnGet()
    {
        var result = await HttpContext.AuthenticateAsync(
            IdentityServerConstants.ExternalCookieAuthenticationScheme);
        if (result?.Succeeded != true)
            throw new InvalidOperationException($"External authentication error: {result?.Failure}");

        var external = result.Principal!;
        var scheme = result.Properties!.Items["scheme"]!;
        var returnUrl = result.Properties.Items.TryGetValue("returnUrl", out var r) && !string.IsNullOrEmpty(r)
            ? r : "~/";

        var externalId = (external.FindFirst("sub") ?? external.FindFirst(ClaimTypes.NameIdentifier))!.Value;
        var user = _users.FindByExternalProvider(scheme, externalId)
                   ?? _users.AutoProvisionUser(scheme, externalId, external.Claims.ToList());

        await HttpContext.SignInAsync(new IdentityServerUser(user.SubjectId)
        {
            DisplayName = user.Username,
            IdentityProvider = scheme
        });

        await HttpContext.SignOutAsync(IdentityServerConstants.ExternalCookieAuthenticationScheme);

        // back to /connect/authorize/callback?... so IdentityServer completes the protocol
        if (await _interaction.IsValidReturnUrl(returnUrl) || Url.IsLocalUrl(returnUrl))
            return Redirect(returnUrl);

        return Redirect("~/");
    }
}
```

Key points:
- `AddOidcStateDataFormatterCache("corporate-idp")` keeps the URL short (>2000 chars issue gone).
- Keep `returnUrl` in `AuthenticationProperties.Items`, not as `RedirectUri` — `RedirectUri` is the callback page.
- Never parse `returnUrl`; validate before redirecting; delete the external cookie.
