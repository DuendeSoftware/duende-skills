# Skipping the login page with an IdP hint

## Client side

Send `acr_values=idp:Google` on the authorize request. With oidc-client-ts:

```js
await userManager.signinRedirect({ acr_values: "idp:Google" });
```

(Scheme name must match the external handler registered in IdentityServer, e.g. `.AddGoogle("Google", ...)`.)

Make sure the client is allowed to use it — if `IdentityProviderRestrictions` is set on the client, it must include `"Google"`.

## Login page

IdentityServer parses `idp:` into `AuthorizationRequest.IdP`. The login page must check it and immediately trigger the external challenge instead of rendering UI:

```csharp
public async Task<IActionResult> OnGet(string? returnUrl)
{
    var context = await _interaction.GetAuthorizationContextAsync(returnUrl);

    if (context?.IdP != null && await _schemeProvider.GetSchemeAsync(context.IdP) != null)
    {
        var local = context.IdP == IdentityServerConstants.LocalIdentityProvider;
        if (!local)
        {
            // optional: validate against client restrictions
            if (context.Client.IdentityProviderRestrictions.Any() &&
                !context.Client.IdentityProviderRestrictions.Contains(context.IdP))
                return Page();

            return RedirectToPage("/ExternalLogin/Challenge", new { scheme = context.IdP, returnUrl });
        }
    }
    // build normal login UI ...
    return Page();
}
```

The Challenge page stores `returnUrl` and `scheme` in `AuthenticationProperties.Items` and calls `Challenge(props, scheme)`; the callback reads the external cookie, signs in with `IdentityServerUser { IdentityProvider = "Google" }`, deletes the external cookie, and redirects to `returnUrl` (validated via `IsValidReturnUrl`/the interaction context).
