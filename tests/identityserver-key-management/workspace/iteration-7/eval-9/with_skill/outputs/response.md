# SAML with static key management

## What you need to configure

With static key management, SAML needs an **X.509 certificate that contains an RSA private key**, registered as the signing credential:

```csharp
using System.Security.Cryptography.X509Certificates;
using Microsoft.IdentityModel.Tokens;

var cert = X509CertificateLoader.LoadPkcs12(
    File.ReadAllBytes(builder.Configuration["Signing:CertPath"]!),
    builder.Configuration["Signing:CertPassword"]);

builder.Services.AddIdentityServer(options =>
{
    options.KeyManagement.Enabled = false; // static key management
})
    .AddSigningCredential(cert, SecurityAlgorithms.RsaSha256);
    // + your SAML component registration
```

- It must be **RSA**. The default SAML signing service supports RSA only, not ECDSA (`ES*`) keys.
- It must **include the private key**. SAML responses and assertions are signed with it.
- The **same** credential signs both OIDC tokens and SAML messages.

## Why `AddDeveloperSigningCredential()` / a raw RSA key doesn't work

SAML IdP metadata publishes signing keys as **X.509 certificates** (`<KeyDescriptor>` / `<X509Certificate>`), and service providers expect a certificate. A raw `RsaSecurityKey`, such as the one `AddDeveloperSigningCredential()` creates (stored as `tempkey.jwk`) or any other manually registered raw RSA key, has no certificate. With **static** key management, IdentityServer does **not** wrap such keys in a certificate for you, so SAML can't publish or use them. (OIDC doesn't care, because JWKS can publish a bare RSA key.) Also, `AddDeveloperSigningCredential` is for development only.

Under **automatic** key management this would be different: the SAML component automatically wraps the managed RSA keys in self-signed X.509 certificates. There you don't even need `UseX509Certificate = true` just for SAML.

## How rotation is shared between OIDC and SAML

- There is one set of signing credentials, one key store and **one rotation schedule** for both protocols. During a rollover, public keys are published **in parallel** in the OIDC JWKS endpoint and in the SAML IdP metadata.
- **Static keys (your case):** you rotate by hand with the phased approach. Use **certificates** for both the old and the new key:
  1. `AddSigningCredential(oldCert)` + `AddValidationKey(newCert)`. The new key is announced in JWKS and metadata. Wait for clients and SPs to refresh.
  2. `AddSigningCredential(newCert)` + `AddValidationKey(oldCert)`. Wait for old tokens and messages to expire.
  3. Remove the old certificate.
- **Automatic keys:** `PropagationTime` sets how long a new key is in metadata before it signs. Make it long enough for every SP to re-fetch IdP metadata. `RetentionDuration` keeps the previous certificate in metadata (and the key in JWKS) while old messages and tokens are still validated.
- **SPs with a statically configured IdP certificate** (they don't refresh metadata) must be given the new certificate on every rotation. Coordinate this with them ahead of the switch.
- If SAML needs its own certificate, its own rotation schedule, or an external key system (HSM/KMS), implement a custom `ISamlSigningService`. Note that SAML signing doesn't go through `ITokenCreationService`.
