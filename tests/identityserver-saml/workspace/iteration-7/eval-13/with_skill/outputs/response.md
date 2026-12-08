# RequestedAuthnContext (MFA) and RSK `EncryptAssertions`

## 1. Is the MFA requirement enforced? **No.**

`DefaultAuthnContextMappings` (and the per-SP `AuthnContextMappings`) only **describe** how the user authenticated. They fill the assertion's `AuthnContextClassRef`: the user's `acr` is looked up first, then each `amr` value, and the first match wins. If nothing matches, the value is `urn:oasis:names:tc:SAML:2.0:ac:classes:unspecified`.

They do **not** enforce the SP's `RequestedAuthnContext`, and the default `ISaml2SsoInteractionResponseGenerator` is sealed and ignores it. A password-only user still gets an assertion, just with a non-MFA class ref.

```csharp
.AddSaml(saml =>
{
    saml.DefaultAuthnContextMappings = new Dictionary<string, string>
    {
        ["pwd"] = "urn:oasis:names:tc:SAML:2.0:ac:classes:PasswordProtectedTransport",
        ["mfa"] = "urn:oasis:names:tc:SAML:2.0:ac:classes:MobileTwoFactorContract"
    };
})
```

(A per-SP `AuthnContextMappings` **replaces** the defaults rather than merging with them.)

### Enforce it yourself

**Option A: in the login UI.**

```csharp
var ctx = await _interaction.GetAuthenticationContextAsync(returnUrl, HttpContext.RequestAborted);
if (ctx is SamlAuthenticationContext saml &&
    saml.RequestedAuthnContext?.AuthnContextClassRefs
        .Contains("urn:oasis:names:tc:SAML:2.0:ac:classes:MobileTwoFactorContract") == true)
{
    // require the second factor, then sign in with amr including "mfa"
}
```

When signing in, issue `amr = "mfa"` (`IdentityServerUser.AuthenticationMethods`) so the mapping emits the MFA class ref.

**Option B: decorate `ISaml2SsoInteractionResponseGenerator`.** Wrap the default (decorator, since it's sealed). If the request has a `RequestedAuthnContext` that needs MFA and the current session's `amr` lacks `mfa`, return a result that sends the user to login/step-up. For `IsPassive` requests, or if MFA can't be met, return a `NoAuthnContext` failure instead.

```csharp
public class MfaEnforcingInteractionGenerator(ISaml2SsoInteractionResponseGenerator inner)
    : ISaml2SsoInteractionResponseGenerator
{
    // signature per the extensibility reference
    public async Task<...> ProcessInteractionAsync(... request, CancellationToken ct)
    {
        var result = await inner.ProcessInteractionAsync(request, ct);
        if (result.IsLogin || result.IsError) return result;
        if (RequiresMfa(request) && !request.Subject.HasClaim("amr", "mfa"))
            return /* login / step-up result, or NoAuthnContext error if passive */;
        return result;
    }
}
```

Register it after `AddSaml()`, decorating the default.

## 2. RSK `EncryptAssertions = true`

**Assertion encryption isn't supported** in Duende's built-in SAML IdP, and there's no equivalent setting. **Remove `EncryptAssertions`** from the migrated config. Per-SP `Certificates` are only the SP's public certs for **verifying** its signatures. The IdP doesn't encrypt.

What to do:
- Make sure the SP accepts unencrypted assertions, sent over HTTPS to an HTTP-POST ACS.
- Sign: prefer `SigningBehavior = SamlSigningBehavior.SignResponse`, or keep `SignAssertion`.
- Keep sensitive attributes out of the assertion with `AllowedScopes`/`RequestedClaimTypes`.

Other RSK renames while you're at it: `ClaimsMapping`→`ClaimMappings`, `AllowIdpInitiatedSso`→`AllowIdpInitiated`, `SignAssertions`→`SigningBehavior`. `AllowedScopes` is new and **required**, and SLO endpoints must use `HttpRedirect` (HttpPost SLO is silently skipped).
