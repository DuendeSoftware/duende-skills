# v8 licensing changes

## What changed
- License keys are signed JWTs. v8 products validate them with new signing keys, and the validation expects a `kid` in the header. Older keys issued before v8 were signed differently and have no `kid`.
- License enforcement is stricter. In v7, using a feature outside your edition (such as Server-Side Sessions on an edition that doesn't include it) or running without a valid key only **logged warnings**. In v8, a configured license that doesn't cover a feature you enabled **fails at startup**.

## Problem 1: BFF throws `IDX10503 ... Token does not have a kid`
The key you pasted is an old-format key, or an IdentityServer key, not valid for BFF v8 key validation. Fix:
- Download a new key from the Duende portal that is issued for v8 and includes BFF. Use the whole key as one string, with no line breaks or whitespace.
- Configure it, for example in `appsettings`: `services.AddBff(o => o.LicenseKey = config["Duende:LicenseKey"])`.

## Problem 2: Startup failure about Server-Side Sessions on IdentityServer
You call `.AddServerSideSessions()` but your license edition (for example Starter) doesn't include that feature. v8 enforces this at startup. Either:
- Upgrade to an edition that includes Server-Side Sessions (Business or Enterprise), and get an updated key, or
- Remove `.AddServerSideSessions()` if you don't need it. This affects session management, back-channel logout and inactivity timeout.

In both cases, the license for v8 must be current and must match the product and features you use. Contact Duende licensing if your key should already cover them.
