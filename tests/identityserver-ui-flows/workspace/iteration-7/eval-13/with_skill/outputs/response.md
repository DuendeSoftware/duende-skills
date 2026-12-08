# Denying a SAML authentication request with the right status

Use the same API as for OIDC: get the authentication context from the `returnUrl` and call `DenyAuthenticationAsync` with an `InteractionError`. IdentityServer turns it into a SAML `Response` with top-level status `Responder` plus a second-level status derived from the error.

```csharp
public async Task<IActionResult> OnPost()
{
    var context = await _interaction.GetAuthenticationContextAsync(
        Input.ReturnUrl, HttpContext.RequestAborted);

    if (Input.Button == "cancel")
    {
        if (context != null)
        {
            // Cancel -> Responder / AuthnFailed
            await _interaction.DenyAuthenticationAsync(context, InteractionError.AccessDenied,
                "User cancelled the login");
            return Redirect(Input.ReturnUrl!);   // valid: context was resolved
        }
        return Redirect("~/");
    }
    // ...
}

// MFA step-up page: user can't complete the second factor
public async Task<IActionResult> OnPostCannotCompleteMfa()
{
    var context = await _interaction.GetAuthenticationContextAsync(
        Input.ReturnUrl, HttpContext.RequestAborted);
    if (context == null) return Redirect("~/");

    // Requested AuthnContext can't be satisfied -> Responder / NoAuthnContext
    await _interaction.DenyAuthenticationAsync(context,
        InteractionError.UnmetAuthenticationRequirements,
        "Second factor could not be completed");

    return Redirect(Input.ReturnUrl!);
}
```

## Mapping

| `InteractionError` | SAML status (top / second level) |
|---|---|
| `AccessDenied`, `LoginRequired`, `AccountSelectionRequired`, `TemporarilyUnavailable` | `Responder` / `AuthnFailed` |
| `InteractionRequired` | `Responder` / `NoPassive` |
| `ConsentRequired` | `Responder` / `RequestDenied` |
| `UnmetAuthenticationRequirements` | `Responder` / `NoAuthnContext` |

So: **Cancel → `AccessDenied` (→ `AuthnFailed`)**, **failed step-up MFA → `UnmetAuthenticationRequirements` (→ `NoAuthnContext`)**.

For OIDC clients the very same code returns `access_denied` or `unmet_authentication_requirements` to the client's redirect URI, so one login page handles both protocols. Don't hand-craft SAML responses, and don't sign the user in when denying; always redirect only to a `returnUrl` for which the context resolved.
