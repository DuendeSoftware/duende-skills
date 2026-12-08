# Fixing long `state` and lost returnUrl for `corporate-idp`

## 1. State too long → server-side state

The OIDC handler serializes `AuthenticationProperties` (including your returnUrl) into `state`. Duende IdentityServer provides a distributed-cache backed state formatter:

```csharp
builder.Services.AddDistributedMemoryCache(); // use Redis/SQL in multi-instance production

builder.Services.AddAuthentication()
    .AddOpenIdConnect("corporate-idp", "Corporate", options =>
    {
        options.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        options.SignOutScheme = IdentityServerConstants.SignoutScheme;
        options.Authority = "https://corporate-idp.example.com";
        options.ClientId = "...";
        options.ClientSecret = "...";
        options.ResponseType = "code";
        options.UsePkce = true;
        options.CallbackPath = "/signin-corporate-idp";
        options.MapInboundClaims = false;
    })
    .AddOidcStateDataFormatterCache("corporate-idp");
```

`AddOidcStateDataFormatterCache` (on `AuthenticationBuilder`, from Duende.IdentityServer) stores the properties in `IDistributedCache` and only a short key goes into `state`. Call with no args to apply to all OIDC schemes.

## 2. Preserve returnUrl: Challenge

```csharp
public IActionResult OnGet(string scheme, string? returnUrl)
{
    returnUrl = string.IsNullOrEmpty(returnUrl) ? "~/" : returnUrl;
    if (!Url.IsLocalUrl(returnUrl) && !_interaction.IsValidReturnUrl(returnUrl))
        throw new ArgumentException("invalid return URL");

    var props = new AuthenticationProperties
    {
        // must point to YOUR callback page, not the returnUrl
        RedirectUri = Url.Page("/ExternalLogin/Callback"),
        Items =
        {
            { "returnUrl", returnUrl },
            { "scheme", scheme }
        }
    };
    return Challenge(props, scheme);
}
```

Common bugs that cause landing on the home page: not passing `returnUrl` from the login page to the challenge link (`asp-route-returnUrl="@Model.Input.ReturnUrl"`), setting `RedirectUri = returnUrl` and skipping the callback, or the state being truncated/lost.

## 3. Callback

```csharp
public async Task<IActionResult> OnGet()
{
    var result = await HttpContext.AuthenticateAsync(IdentityServerConstants.ExternalCookieAuthenticationScheme);
    if (result?.Succeeded != true) throw new InvalidOperationException("External authentication error");

    var ext = result.Principal!;
    var sub = (ext.FindFirst("sub") ?? ext.FindFirst(ClaimTypes.NameIdentifier))!.Value;
    var provider = result.Properties!.Items["scheme"]!;
    var user = _users.FindByExternalProvider(provider, sub)
               ?? _users.AutoProvisionUser(provider, sub, ext.Claims.ToList());

    var claims = new List<Claim>();
    var sid = ext.FindFirst("sid");
    if (sid != null) claims.Add(new Claim("sid", sid.Value));

    var localProps = new AuthenticationProperties();
    var idToken = result.Properties.GetTokenValue("id_token");
    if (idToken != null) localProps.StoreTokens(new[] { new AuthenticationToken { Name = "id_token", Value = idToken } });

    await HttpContext.SignInAsync(new IdentityServerUser(user.SubjectId)
    {
        DisplayName = user.Username,
        IdentityProvider = provider,
        AdditionalClaims = claims
    }, localProps);

    await HttpContext.SignOutAsync(IdentityServerConstants.ExternalCookieAuthenticationScheme);

    var returnUrl = result.Properties.Items.TryGetValue("returnUrl", out var r) && r != null ? r : "~/";
    var context = await _interaction.GetAuthorizationContextAsync(returnUrl);
    if (context != null || Url.IsLocalUrl(returnUrl))
        return Redirect(returnUrl); // back to /connect/authorize/callback?...
    return Redirect("~/");
}
```

Ensure the external cookie (`idsrv.external`) survives the cross-site POST/redirect: it uses `SameSite=None` + `Secure` by default, so the site must run on HTTPS.
