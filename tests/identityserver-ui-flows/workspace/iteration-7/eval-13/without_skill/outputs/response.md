# Denying a SAML request from the login page

For OIDC you call `IIdentityServerInteractionService.DenyAuthorizationAsync(context, AuthorizationError.AccessDenied)` and redirect to the returnUrl. For a SAML-initiated request the same principle applies: tell IdentityServer the request was denied and let it produce the SAML `<Response>` with an error status, rather than just redirecting somewhere.

Map your reasons to SAML status codes:

| Situation | Top-level status | Second-level status |
|---|---|---|
| User clicked Cancel | `urn:oasis:names:tc:SAML:2.0:status:Responder` | `urn:oasis:names:tc:SAML:2.0:status:RequestDenied` (or `AuthnFailed`) |
| Step-up / MFA can't be satisfied (requested `RequestedAuthnContext` not met) | `Responder` | `urn:oasis:names:tc:SAML:2.0:status:NoAuthnContext` |
| `IsPassive` / no session | `Responder` | `NoPassive` |

Sketch:

```csharp
public async Task<IActionResult> OnPostCancel(string returnUrl)
{
    var context = await _interaction.GetAuthorizationContextAsync(returnUrl);
    if (context != null)
    {
        await _interaction.DenyAuthorizationAsync(context, AuthorizationError.AccessDenied);
        return Redirect(returnUrl);
    }

    // SAML request: use the SAML interaction service
    var saml = await _samlInteraction.GetAuthenticationRequestContextAsync(returnUrl);
    if (saml != null)
    {
        await _samlInteraction.DenyAuthenticationAsync(saml, SamlStatusCodes.RequestDenied);
        return Redirect(returnUrl);
    }
    return Redirect("~/");
}

public async Task<IActionResult> OnPostMfaUnavailable(string returnUrl)
{
    var saml = await _samlInteraction.GetAuthenticationRequestContextAsync(returnUrl);
    await _samlInteraction.DenyAuthenticationAsync(saml!, SamlStatusCodes.NoAuthnContext);
    return Redirect(returnUrl);
}
```

The exact type/method names of the SAML interaction service depend on your IdentityServer SAML version — check the API in your package. Key points: never just sign the user in without MFA, don't redirect straight to the SP's ACS yourself, and use `NoAuthnContext` for unmet step-up so the SP can distinguish it from a user cancel (`RequestDenied`/`AuthnFailed`).
