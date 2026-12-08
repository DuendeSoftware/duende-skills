# Why SAML signing fails with AddDeveloperSigningCredential()

`AddDeveloperSigningCredential()` creates a raw RSA key (stored in `tempkey.jwk`) with no X.509 certificate around it. That works for OIDC and JWTs, because a JWT only needs a key and a `kid`.

SAML is different:

- It signs with XML Digital Signature, which needs an `X509SigningCredentials` (a certificate).
- The IdP metadata publishes the certificate in `<KeyInfo><X509Data><X509Certificate>`, and SPs use that certificate to validate signatures.

With only a bare RSA key, IdentityServer has no certificate to sign with or to publish, so signing fails.

## The fix: use an X.509 certificate, even in development

```csharp
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;

X509Certificate2 cert;
if (builder.Environment.IsDevelopment())
{
    // Self-signed certificate for development
    using var rsa = RSA.Create(2048);
    var req = new CertificateRequest("CN=IdentityServer SAML Dev", rsa,
        HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
    cert = req.CreateSelfSigned(DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddYears(2));
    // Persist the certificate to disk so it stays the same across restarts
    // (otherwise SPs must re-import the metadata every time).
}
else
{
    cert = X509CertificateLoader.LoadPkcs12FromFile(path, password); // or load from Key Vault / the certificate store
}

builder.Services.AddIdentityServer()
    .AddSigningCredential(cert, SecurityAlgorithms.RsaSha256)
    .AddSaml();
```

## Tips

- Use RSA-SHA256. SHA-1 is deprecated.
- The certificate must include its private key.
- Persist the certificate. SPs pin the certificate from your metadata, so a new one on every restart breaks them.
- In production, use a proper certificate from Azure Key Vault or the certificate store, and plan for rollover (publish the next certificate in metadata before you switch to it).
- Automatic key management, if you use it, also produces keys that SAML may not be able to use. Add an explicit X.509 credential for SAML.
