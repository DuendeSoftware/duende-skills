# Why SAML signing fails with `AddDeveloperSigningCredential()`

SAML XML signatures need an **X.509 certificate with a private key**. IdentityServer's OIDC tokens can be signed with a raw RSA key, but SAML can't.

- **Automatic Key Management (RSA)** keys are auto-wrapped in a self-signed X.509 container, so SAML works without any extra setup.
- **Manually registered raw RSA keys, including `AddDeveloperSigningCredential()`**, **cannot be auto-wrapped**. The developer credential is a bare RSA key (`tempkey.jwk`), so there's no certificate for the SAML signing service to use and signing fails.

OIDC and SAML share the same signing credentials. Whatever you register applies to both.

## What to do instead

### Option A: Automatic Key Management
Remove `AddDeveloperSigningCredential()` and let key management run (it's on by default with a licensed edition, and in development):

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.KeyManagement.Enabled = true;   // default
})
    .AddSaml();
```

### Option B: An X.509 certificate with a private key

```csharp
// Dev: create one
// dotnet dev-certs won't do; use e.g.:
// openssl req -x509 -newkey rsa:2048 -keyout key.pem -out cert.pem -days 365 -nodes -subj "/CN=IdentityServer SAML Dev"
// openssl pkcs12 -export -out signing.pfx -inkey key.pem -in cert.pem -password pass:dev

var cert = X509CertificateLoader.LoadPkcs12FromFile("signing.pfx", "dev");

builder.Services.AddIdentityServer(options => options.KeyManagement.Enabled = false)
    .AddSigningCredential(cert)         // X.509 with private key (RSA)
    .AddSaml();
```

In production, load it from Key Vault or a certificate store.

## Caveats
- The default SAML signing service is **RSA-only**. EC certificates via `UseX509Certificate` aren't supported. Use RSA, or write a custom `ISamlSigningService`.
- If your OIDC signing goes through a cloud KMS with a custom `ITokenCreationService`, that doesn't cover SAML. SAML reads the signing credential directly, so you need a custom `ISamlSigningService` for KMS/HSM signing.
- After changing keys, SPs need the new certificate from `/Saml2` metadata, which they cache (default 12h).
