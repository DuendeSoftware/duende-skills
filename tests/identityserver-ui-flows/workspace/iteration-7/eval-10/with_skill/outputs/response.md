# Tenant branding via `acr_values=tenant:acme`

## Reading it

IdentityServer parses well-known `acr_values` entries and removes them from `AcrValues`; the tenant is exposed as `AuthorizationRequest.Tenant`:

```csharp
public async Task<IActionResult> OnGet(string? returnUrl)
{
    var context = await _interaction.GetAuthorizationContextAsync(returnUrl);
    var tenant = context?.Tenant;           // "acme" or null if not requested

    Branding = tenant is null
        ? _branding.Default
        : await _branding.GetForTenantAsync(tenant) ?? _branding.Default;  // unknown tenant -> default
    Input.ReturnUrl = returnUrl;
    return Page();
}
```

Hints combine: `acr_values=idp:Google tenant:acme`. Client side (ASP.NET Core OIDC handler):

```csharp
options.Events.OnRedirectToIdentityProvider = ctx =>
{
    ctx.ProtocolMessage.AcrValues = "tenant:acme";
    return Task.CompletedTask;
};
```

## Storing it in the session

```csharp
public async Task<IActionResult> OnPost()
{
    var context = await _interaction.GetAuthorizationContextAsync(Input.ReturnUrl);
    var tenant = context?.Tenant;

    if (!_users.ValidateCredentials(Input.Username, Input.Password)) { /* error */ }
    var user = _users.FindByUsername(Input.Username);

    // The tenant is an UNTRUSTED hint: verify membership server-side
    if (tenant != null && !await _tenants.IsMemberAsync(user.SubjectId, tenant))
    {
        ModelState.AddModelError("", "You don't have access to this organization.");
        return Page();
    }

    var isuser = new IdentityServerUser(user.SubjectId)
    {
        DisplayName = user.Username,
        Tenant = tenant          // issues the `tenant` session claim
    };
    await HttpContext.SignInAsync(isuser);

    if (context != null) return Redirect(Input.ReturnUrl!);
    return Redirect("~/");
}
```

The `tenant` claim lives in the session cookie only. If APIs/clients need it in tokens, emit it from your `IProfileService` (e.g. copy from `context.Subject.FindFirst("tenant")` when requested).

## Forcing re-login on tenant switch

By default an existing session is reused even if a different tenant is requested. Turn on validation:

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.UserInteraction.LoginUrl = "/Account/Login";
    options.ValidateTenantOnAuthorization = true;
});
```

Now if the requested tenant differs from the session's `tenant` claim (or the session has none), IdentityServer shows the login page again instead of silently issuing tokens. (With `prompt=none` the client gets `login_required`.)

## Caveats
- Never treat `tenant:` as proof of membership — always check it.
- It's just a hint for branding, user-lookup scoping and HRD. It is not Spaces: Spaces give real data/issuer isolation, are selected by the server from origin/path, and are never chosen via `acr_values`.
- Also available on CIBA (`BackchannelUserLoginRequest.Tenant`) and SAML `AuthnContextClassRef`; it's not processed at the token endpoint.
