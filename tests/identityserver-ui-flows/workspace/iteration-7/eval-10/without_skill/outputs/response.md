# Tenant branding via `acr_values=tenant:acme`

## 1. Read it on the login page

`IIdentityServerInteractionService.GetAuthorizationContextAsync(returnUrl)` returns an `AuthorizationRequest` with `Tenant` already parsed from `acr_values` (`tenant:` prefix). The raw list is in `AcrValues`.

```csharp
public async Task<IActionResult> OnGet(string? returnUrl)
{
    var context = await _interaction.GetAuthorizationContextAsync(returnUrl);
    Tenant = context?.Tenant; // "acme"
    Branding = _brandingStore.Get(Tenant); // logo, colors, etc.
    ...
}
```

## 2. Store it in the session

Add the tenant as a claim when signing in:

```csharp
var isuser = new IdentityServerUser(user.SubjectId)
{
    DisplayName = user.Username,
    AdditionalClaims = { new Claim("tenant", context?.Tenant ?? "default") }
};
await HttpContext.SignInAsync(isuser, props);
```

## 3. Force re-login when tenant changes

Implement a custom authorize interaction response generator: if the user is logged in but their session's tenant differs from the requested one, return `IsLogin = true`.

```csharp
public class TenantAwareInteractionResponseGenerator : AuthorizeInteractionResponseGenerator
{
    public TenantAwareInteractionResponseGenerator(
        IdentityServerOptions options, IClock clock,
        ILogger<AuthorizeInteractionResponseGenerator> logger,
        IConsentService consent, IProfileService profile)
        : base(options, clock, logger, consent, profile) { }

    protected override async Task<InteractionResponse> ProcessLoginAsync(ValidatedAuthorizeRequest request)
    {
        var result = await base.ProcessLoginAsync(request);
        if (result.IsLogin || result.IsError) return result;

        var requested = request.Tenant;
        var current = request.Subject?.FindFirst("tenant")?.Value;
        if (!string.IsNullOrEmpty(requested) && requested != current)
        {
            if (request.PromptModes.Contains(OidcConstants.PromptModes.None))
                return new InteractionResponse { Error = OidcConstants.AuthorizeErrors.LoginRequired };
            return new InteractionResponse { IsLogin = true };
        }
        return result;
    }
}

builder.Services.AddIdentityServer(...)
    .AddAuthorizeInteractionResponseGenerator<TenantAwareInteractionResponseGenerator>();
```

(Constructor signature varies slightly between versions — match your installed version.) On the login page, when signing in for a new tenant the new `SignInAsync` replaces the existing session cookie.
