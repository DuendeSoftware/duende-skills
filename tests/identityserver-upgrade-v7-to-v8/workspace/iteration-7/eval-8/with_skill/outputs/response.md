# v8 licensing: why both errors happen

## What changed in v8

1. **New license key format.** A v8 key is a signed JWT with a `kid` header.
   - **Old (v7-format) keys still work on IdentityServer v8 core.** You don't need a new key just to run v8.
   - **A v8-format key does *not* work on IdentityServer v7 or earlier, or on the BFF Security Framework runtime.** It fails signature validation.
   - A v8-format key **is required** to use the **SAML** or **Duende User Management** add-ons in production.
2. **Unlicensed features are enforced differently.** v7 and earlier silently *disabled* some unlicensed features at runtime (server-side sessions, DPoP, resource isolation, PAR, dynamic providers, CIBA). v8 no longer disables them. When a license is present but doesn't include a feature, it does one of two things:

| Tier | Behavior | Features |
|---|---|---|
| A | **Throws during startup validation** | Server-Side Sessions, Automatic Key Management, SAML (IdP and SP) |
| B | Logs a warning (rate-limited, about once every 5 minutes) | DPoP, Resource Isolation, CIBA, Dynamic Identity Providers, FAPI/conformance, User Management |

   If **no** license is configured (dev and non-production), Tier A features only log, they don't throw.
3. **Editions became plans.** Starter/Business/Enterprise became Lite/Standard/Advanced (plus Custom), and entitlements are expressed as SKUs. In code, `IdentityServerLicense.Current` becomes `LicenseInformation.Current`, and `LicenseEdition` becomes `EntitledSkus`.

## Issue 1: BFF throws `IDX10503: Signature validation failed. Token does not have a kid.`

That exact error means a **v8-format key was loaded into a runtime that only understands the older format**. In your case that's the BFF.

**Fix:** give the BFF app your **previous (v7-format) license key**. Keep the v8 key for the IdentityServer host only. If you keep keys in shared configuration (`Duende:LicenseKey`), split them so each app reads its own. For example, IdentityServer reads `Duende:IdentityServer:LicenseKey` and BFF reads its own setting. You can also keep the old key on the IdentityServer v8 host if you don't need the SAML or User Management add-ons in production.

## Issue 2: The IdentityServer v8 host now throws at startup about Server-Side Sessions

In v7, an unlicensed Server-Side Sessions feature produced a warning (or was quietly disabled). In v8 it is a **Tier A** feature: if a license is configured but doesn't include Server-Side Sessions, **startup fails**. This is an intentional reversal, so a licensing gap can't silently degrade production.

**Fix:** choose one.
- **Get the entitlement.** Upgrade your plan or license to one that includes Server-Side Sessions (for example Standard or Advanced, or an add-on), then deploy that key.
- **Or stop using the feature.** Remove `.AddServerSideSessions()` (and any custom `IServerSideSessionStore`) if you don't actually need it.
- Check which key is actually loaded. Confirm it's the intended one; `LicenseInformation.Current` shows `EntitledSkus`.

**Prevent this in future:** run your **production license key in lower environments**, such as staging, so entitlement gaps surface before production. Without any key, dev only logs, which hides the problem.
