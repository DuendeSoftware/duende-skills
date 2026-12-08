# SAML SP single logout changes in IdentityServer 8.0.11

## 1. IdP-initiated LogoutRequest now only ends the session it names

Before, any IdP-initiated `LogoutRequest` could end the current session. From 8.0.11, IdentityServer compares the request's NameID / SessionIndex with the session. To do that, the session must carry three claims from the external SAML result (analogous to copying `sid` for OIDC):

- `https://duendesoftware.com/Saml2/Scheme`
- `https://duendesoftware.com/Saml2/LogoutNameIdentifier`
- `https://duendesoftware.com/Saml2/SessionIndex`

Behaviour:
- Session has all three → only ended if the request matches.
- Session missing any → permissive fallback: any IdP-initiated `LogoutRequest` still ends it (likely why some behave as before).
- Request names a different user than the session → refused with a `Requester` `LogoutResponse` (session not ended).

### External login callback

```csharp
private static readonly string[] SamlSessionClaims =
{
    "https://duendesoftware.com/Saml2/Scheme",
    "https://duendesoftware.com/Saml2/LogoutNameIdentifier",
    "https://duendesoftware.com/Saml2/SessionIndex"
};

public async Task<IActionResult> OnGet()
{
    var result = await HttpContext.AuthenticateAsync(
        IdentityServerConstants.ExternalCookieAuthenticationScheme);
    if (result?.Succeeded != true) throw new InvalidOperationException("External authentication error");

    var external = result.Principal!;
    var scheme = result.Properties!.Items["scheme"]!;
    var returnUrl = result.Properties.Items["returnUrl"] ?? "~/";

    var user = await FindOrProvisionAsync(scheme, external);

    var additionalClaims = new List<Claim>();
    foreach (var type in SamlSessionClaims)
    {
        var c = external.FindFirst(type);
        if (c != null) additionalClaims.Add(new Claim(type, c.Value));
    }
    // OIDC equivalent
    var sid = external.FindFirst("sid");
    if (sid != null) additionalClaims.Add(new Claim("sid", sid.Value));

    await HttpContext.SignInAsync(new IdentityServerUser(user.SubjectId)
    {
        DisplayName = user.DisplayName,
        IdentityProvider = scheme,
        AdditionalClaims = additionalClaims
    });

    await HttpContext.SignOutAsync(IdentityServerConstants.ExternalCookieAuthenticationScheme);

    return await _interaction.IsValidReturnUrl(returnUrl) || Url.IsLocalUrl(returnUrl)
        ? Redirect(returnUrl) : Redirect("~/");
}
```

Existing sessions created before the change lack the claims and fall back permissively until users sign in again.

## 2. HTTP-Redirect binding: RelayState must be signed

With HTTP-Redirect, a `LogoutRequest` that includes `RelayState` is now rejected unless the **query-string signature** (`SigAlg` + `Signature`) covers it. An XML signature embedded in the message does not cover `RelayState`. Also rejected with a SAML exception:
- duplicate `SAMLRequest` / `SAMLResponse` / `RelayState` / `SigAlg` / `Signature` parameters,
- `SigAlg` without `Signature`.

Fix on the customer IdP: sign redirect-binding logout messages with the query-string signature (including `RelayState`), or drop `RelayState`, or switch SLO to HTTP-POST (unaffected).

`MaxXmlNestingDepth` (default 32) also caps inbound message nesting.

## Other checks
- If you accept IdP-initiated SSO (`AllowUnsolicitedAuthnResponse = true`), `IdpInitiatedCallbackUrl` must be set.
- Startup validation throws `OptionsValidationException` for bad `SpEntityId`, `IdpEntityId`, `SingleSignOnServiceUrl`, unloadable `SigningCertificatesBase64`, or missing `SpSigningCertificateBase64` with `AuthnRequestSigningBehavior = Always`.
