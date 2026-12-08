# FIPS 140-3 and IdentityServer

**Short answer:** IdentityServer doesn't have its own "FIPS mode" toggle. It doesn't implement cryptography itself; it uses .NET's cryptography APIs, which delegate to the operating system's crypto provider (CNG on Windows, OpenSSL on Linux, Apple CryptoKit/Security on macOS). FIPS compliance therefore comes from running on a **FIPS-validated crypto module in FIPS mode** — e.g. Windows with the FIPS policy enabled, or RHEL/Ubuntu Pro FIPS with OpenSSL's FIPS provider.

**RS256 is fine.** RSASSA-PKCS1-v1_5 with SHA-256 is a FIPS-approved signature algorithm (FIPS 186-4/186-5), provided the key is ≥ 2048 bits (use 3072+ for longer-term). PS256 (RSA-PSS) and ES256 (ECDSA P-256) are also approved. You don't need to stop using RS256.

What to tell compliance / what to check:
1. **Platform**: run on an OS with FIPS mode enabled and its validated module (check the CMVP certificate for 140-3). Container base images must use the FIPS OpenSSL provider (e.g. UBI FIPS, Ubuntu Pro FIPS images).
2. **Algorithms**: signing with RS256/PS256/ES256; key sizes RSA ≥ 2048, EC P-256/P-384. Avoid anything non-approved (e.g. `none`, MD5, SHA-1 for signatures). Configure via `options.KeyManagement.SigningAlgorithms`.
3. **Hashing secrets**: IdentityServer's `Sha256()`/`Sha512()` secret hashing uses approved hashes. ASP.NET Core Data Protection defaults to AES-256-CBC + HMACSHA256, which are approved. ASP.NET Identity password hashing uses PBKDF2-HMAC-SHA512 — approved.
4. **TLS**: terminate TLS with FIPS-approved suites on a FIPS-mode stack (proxy/load balancer too).
5. **Key storage**: for stricter needs, keep signing keys in an HSM/Key Vault (FIPS 140-3 Level 3) and use a custom signing credential / key store.
6. **Caveat**: "FIPS compliant" applies to the deployed system configuration; Duende itself isn't a validated module and doesn't need to be. Any third-party libraries doing their own crypto (e.g. BouncyCastle) need review.

Example algorithm configuration:
```csharp
builder.Services.AddIdentityServer(o =>
{
    o.KeyManagement.SigningAlgorithms = new[]
    {
        new SigningAlgorithmOptions(SecurityAlgorithms.RsaSha256) { UseX509Certificate = true },
        new SigningAlgorithmOptions(SecurityAlgorithms.EcdsaSha256)
    };
});
```
