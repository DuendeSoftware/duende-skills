# Signing keys for SAML in IdentityServer (static key management)

## What you need
SAML 2.0 signs assertions and responses with XML Digital Signature, and that metadata publishes the signing key as an **X.509 certificate** (`<KeyDescriptor use="signing"><ds:X509Data>`). The SAML signing credential must therefore be an RSA key wrapped in an X.509 certificate, normally loaded from a PFX or certificate store:

```csharp
var cert = X509CertificateLoader.LoadPkcs12FromFile("/certs/signing.pfx", builder.Configuration["Signing:Password"]);

builder.Services.AddIdentityServer(o => o.KeyManagement.Enabled = false)
    .AddSigningCredential(cert, SecurityAlgorithms.RsaSha256); // used for OIDC and SAML
```

## Why `AddDeveloperSigningCredential()` won't work
- By default it creates a bare RSA key (a JWK in `tempkey.jwk`), not a certificate. SAML metadata and SPs expect an X.509 certificate, and many pin the certificate itself.
- It's a development-only key that is stored locally and different on each machine, so it isn't suitable for production federation.
- SAML SPs usually don't fetch keys dynamically the way OIDC clients fetch JWKS. They import metadata or the certificate once, so a random key that changes on its own breaks trust.

## Key rotation across OIDC and SAML
Both protocols use the same signing credential store, so a rotation affects both at once:
- **OIDC:** clients pick up new keys automatically through `jwks_uri`. Add the new key as a validation key first (it's announced), then switch it to signing, then remove the old one.
- **SAML:** SPs often cache metadata or keep the certificate configured by hand. During the overlap period, publish both certificates in the IdP metadata, and give SP administrators enough notice to refresh metadata or import the new certificate before you switch. Use a longer overlap than for OIDC.
- Use RSA (RS256 / rsa-sha256) for the shared key. ECDSA support in SAML SPs is inconsistent.
