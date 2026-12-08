# FIPS 140-3 and IdentityServer: what to tell compliance

## 1. Is there a "FIPS mode"? No.
- IdentityServer implements **no cryptographic algorithms itself** and is not a validated module. It calls .NET, and .NET delegates to the operating system's crypto module:
  - Windows: CNG
  - Linux: OpenSSL (in containers, the OpenSSL build in the base image)
  - macOS: Apple platform crypto
- Neither IdentityServer nor .NET enforces approved algorithms or key sizes. There is **no FIPS mode setting** to turn on.
- FIPS 140-3 compliance therefore comes from **the platform plus your configuration**:
  1. Run on an OS whose crypto module has an **active FIPS 140-3 validation**. Check the NIST CMVP list. FIPS 140-2 validations moved to the historical list on 22 September 2026, so 140-3 is what counts now.
  2. Turn on the OS's FIPS mode.
  3. Configure only approved algorithms and key sizes.
  4. Protect the key material.
  5. Validate the whole solution. Test login, token and logout flows on a FIPS-enabled machine, because non-approved operations may or may not throw.

## 2. Must we stop using RS256? No.
Under FIPS 186-5 these JWT signing algorithms are approved:
- `RS256/384/512` and `PS256/384/512` with RSA **≥ 2048-bit** keys
- `ES256/384/512` (P-256/384/521)

Older guidance to avoid `RS*` has been withdrawn. If your program requires larger keys (for example 3072-bit), raise the size for automatic key management. This applies to all `RS*` and `PS*` keys:

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.KeyManagement.RsaKeySize = 3072;
});
```

## 3. Key material and Data Protection
- Keep private signing keys in a **FIPS 140-3 validated HSM or cloud KMS** where your program requires it.
- The default ASP.NET Core Data Protection algorithms (AES-256-CBC + HMAC-SHA256) are approved. Protect the key ring at rest with a key-encryption key held in a validated module, for example a certificate or Key Vault key backed by a validated HSM.
- Use TLS settings (cipher suites) on your proxies and load balancers that meet the same requirements.

## Short answer for compliance
> "IdentityServer has no FIPS mode because it performs no crypto itself. It uses the OS's validated module. We meet FIPS 140-3 by running on a validated OS crypto module with FIPS mode enabled, using approved algorithms (RS256 with ≥2048-bit RSA is approved, as are PS* and ES*), keeping keys in validated HSM/KMS, and testing the full flows on FIPS-enabled hosts."

Docs: https://docs.duendesoftware.com/identityserver/deployment/fips-compliance/
