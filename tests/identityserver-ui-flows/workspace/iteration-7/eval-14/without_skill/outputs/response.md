# IdP-initiated SLO with the SAML SP after upgrading to 8.0.11

I don't have authoritative release notes for 8.0.11 in front of me, so please verify against the official changelog. The typical cause of this symptom after a patch upgrade is a security hardening of single logout:

1. **Session correlation is stricter.** An IdP-initiated `<LogoutRequest>` is now matched against the `NameID` *and* `SessionIndex` that were recorded at login. If your external login callback doesn't persist those values into the IdentityServer session, the SP can't find the session to end — so some sessions are not terminated.
2. **RelayState handling was tightened.** RelayState on logout is now validated/protected (length and integrity) instead of being blindly echoed or used as a redirect target; unexpected or oversized RelayState causes failures.

## What your external login callback must do

When signing the user in after the SAML external auth, carry over the SAML session identifiers so IdentityServer can link the local session to the upstream IdP session:

```csharp
var result = await HttpContext.AuthenticateAsync(IdentityServerConstants.ExternalCookieAuthenticationScheme);
var externalUser = result.Principal!;
var provider = result.Properties!.Items["scheme"]!;

var nameId    = externalUser.FindFirst(ClaimTypes.NameIdentifier)?.Value;
var sessionIx = externalUser.FindFirst("session_index")?.Value; // claim name per SAML SP handler

var localClaims = new List<Claim>();
if (sessionIx != null) localClaims.Add(new Claim("session_index", sessionIx));

var props = new AuthenticationProperties();
// preserve tokens/props the SAML handler put there (needed for SLO)
foreach (var item in result.Properties.Items) props.Items[item.Key] = item.Value;

var isuser = new IdentityServerUser(user.SubjectId)
{
    DisplayName = user.Username,
    IdentityProvider = provider,
    AdditionalClaims = localClaims
};
await HttpContext.SignInAsync(isuser, props);
await HttpContext.SignOutAsync(IdentityServerConstants.ExternalCookieAuthenticationScheme);
```

Also: register the SP's `SignOutScheme`/logout path properly, don't put your own data in RelayState (store it server-side), and make sure your Logout page completes via `GetLogoutContextAsync` and renders `SignOutIFrameUrl` so downstream clients are notified.
