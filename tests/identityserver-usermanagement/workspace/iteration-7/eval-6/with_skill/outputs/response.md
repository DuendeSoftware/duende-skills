# Authentication methods in Duende User Management

| Method | What it is | Setup |
|---|---|---|
| **OTP** (default) | One-time codes by email/SMS | Register an `IOtpDispatcher` (built-in SMTP via `UseSmtpOtpDispatcher`, or your own) |
| **TOTP** | Authenticator apps (RFC 6238) | Built in; the user enrolls |
| **Passkeys** | WebAuthn/FIDO2, phishing-resistant | Built in; needs browser support and `app.MapUserManagement()` |
| **Passwords** | PBKDF2 username/password | Opt-in; not recommended as the primary method |
| **External** | OIDC/OAuth federation | Standard ASP.NET Core auth handlers |
| **Recovery codes** | Single-use backup codes | Generated when 2FA is set up |

## Passkeys as primary, TOTP as fallback

`AddUserManagement()` already registers the passkey services: ES/RS/PS algorithms, WebAuthn ceremonies, credential storage and challenges. TOTP is built in too. What's left is configuration and UI.

```csharp
builder.Services.AddIdentityServer(o =>
{
    o.UserInteraction.LoginUrl = "/Account/Login";
    o.UserInteraction.LogoutUrl = "/Account/Logout";
})
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddStorage(s => s.AddPostgreSql())
    .AddUserManagement(um => um.Authentication(auth =>
    {
        auth.Configure(o => o.Passkeys.ChallengeSize = 64);   // default 32 bytes, minimum 16
        // Email OTP stays useful for bootstrapping/registration and as a recovery channel:
        auth.UseSmtpOtpDispatcher(smtp => builder.Configuration.GetSection("Smtp").Bind(smtp));
        // 8.1+: optional extra COSE algorithms
        // auth.AddPasskeySignatureVerifier<MyEdDsaVerifier>();
    }));

var app = builder.Build();
// ... schema MigrateAsync ...
app.UseIdentityServer();
app.UseAuthorization();
app.MapUserManagement();   // required for passkey endpoints, including /passkeys/js
app.MapRazorPages();
```

### Suggested flow
1. **Registration/bootstrap**: the user proves their email with OTP. Then prompt them to **register a passkey** right away, using the `/passkeys/js` helper and `navigator.credentials.create`.
2. **Login page**: offer "Sign in with a passkey" first (conditional UI / autofill). If the device has no passkey, show "Use authenticator app" (TOTP).
3. **Enroll TOTP** as the fallback from account settings: show the QR code/secret and verify a first code. Give out **recovery codes** at the same time.
4. Recovery codes cover a lost device. Email OTP can serve as account recovery if your policy allows it.

### Notes
- Passkeys can also be a second factor. TOTP is a fallback here, not a second factor.
- Stored passkey `Transports` are client-reported hints. Don't use them for security decisions.
- Encourage users to register more than one passkey (synced plus a hardware key).
- Avoid passwords as the primary method. If you enable them, combine them with TOTP or a passkey as a second factor.
- The passkey RP ID is your IdentityServer host. Keep it stable.

Docs: https://docs.duendesoftware.com/identityserver/identity/user-management/authentication/overview/
