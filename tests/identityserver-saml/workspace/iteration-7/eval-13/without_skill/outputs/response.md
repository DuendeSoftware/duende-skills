# RequestedAuthnContext and MFA, plus migrating EncryptAssertions

## 1. Is the MFA requirement enforced?

**No, not automatically.** `DefaultAuthnContextMappings` (amr → AuthnContextClassRef) controls the `AuthnContextClassRef` written into the **outgoing** assertion, based on how the user actually authenticated. For example, an `amr` of `mfa` becomes something like `...:MultiFactor` or a custom URI.

It does not force the user through MFA when the SP's `RequestedAuthnContext` asks for it. You have to enforce that yourself in the login flow:

```csharp
// Login page / interaction
var ctx = await _interaction.GetAuthorizationContextAsync(returnUrl); // or the SAML equivalent
var requested = ctx?.AcrValues; // SAML RequestedAuthnContext is surfaced as an acr-like value in many setups
if (requested.Contains("http://schemas.microsoft.com/claims/multipleauthn") &&
    !User.HasClaim("amr", "mfa"))
{
    return RedirectToPage("/Account/Mfa", new { returnUrl });
}
```

After MFA, include `amr=mfa` when you sign in:

```csharp
await HttpContext.SignInAsync(new IdentityServerUser(sub) { AuthenticationMethods = { "pwd", "mfa" } });
```

The mapping then emits the matching AuthnContextClassRef. If you can't satisfy `Comparison="exact"`/`minimum`, return a SAML error status (`NoAuthnContext`) rather than issuing an assertion with a weaker context. Test whether your version validates this itself. Don't assume it does.

## 2. Migrating `EncryptAssertions = true` from the Rock Solid Knowledge (RSK) SAML component

There is no one-to-one flag in Duende's built-in SAML. Check the SP model for assertion encryption support:

- **If it's supported:** configure the SP's encryption certificate (from the SP's metadata, `<KeyDescriptor use="encryption">`) and enable encryption on the SP, using the AES-GCM/RSA-OAEP algorithms the SP supports.
- **If it's not supported in your version:** you can't silently drop it. Assertions would go out unencrypted, which changes your security posture. Instead, either:
  - confirm with the SP that signed assertions over TLS are acceptable, or
  - stay on RSK for that SP until encryption is available.

Also map the other RSK settings carefully: signing behavior, NameID format, and the SLO endpoints.
