# Authentication methods in Duende User Management

Typically supported: password, passwordless email OTP, passkeys (WebAuthn/FIDO2), TOTP authenticator apps (MFA), recovery codes, and external providers via IdentityServer.

## Passkeys primary, TOTP fallback
```csharp
builder.Services.AddIdentityServer()
    .AddUserManagement(um =>
    {
        um.Authentication.Passkeys.Enabled = true;
        um.Authentication.Passkeys.RelyingPartyId = "login.example.com";
        um.Authentication.Passkeys.RelyingPartyName = "Example";
        um.Authentication.Totp.Enabled = true;
        um.Authentication.Totp.Issuer = "Example";
        um.Authentication.Password.Enabled = false;
    })
    .AddSqliteStore("Data Source=users.db");
```

## UX flow
1. Login page offers "Sign in with passkey" (use conditional UI / autofill via `navigator.credentials.get({ mediation: "conditional" })`).
2. Fallback link: "Use authenticator app" → username + TOTP code.
3. Enrollment: after first sign-in (e.g., email verification), prompt the user to register a passkey and set up TOTP so they have a fallback; issue recovery codes too.

## Notes
- Passkeys require HTTPS and a stable RP ID (domain); changing it invalidates registered passkeys.
- TOTP alone as a primary factor is weak; pair it with an identifier and rate-limit attempts.
- Encourage multiple passkeys per user (phone + laptop).
