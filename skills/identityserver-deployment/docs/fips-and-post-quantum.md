## FIPS 140-3 Compliance And Post-Quantum Cryptography

Extends `identityserver-deployment` and `identityserver-key-management`. Docs: https://docs.duendesoftware.com/identityserver/deployment/fips-compliance/ and https://docs.duendesoftware.com/identityserver/deployment/post-quantum-cryptography/

### FIPS 140-3

- FIPS 140-3 replaces 140-2 (all remaining 140-2 validations moved to the CMVP historical list on 2026-09-22).
- IdentityServer implements **no** cryptographic algorithms and is not a validated module. It calls .NET, which delegates to the OS module: CNG (Windows), OpenSSL (Linux), Apple platform crypto (macOS). Neither IdentityServer nor .NET enforces approved algorithms/key sizes; there is **no "FIPS mode" setting**.
- You must: run on an OS whose crypto module has an active FIPS 140-3 validation (check the CMVP list) with FIPS mode enabled (for Linux containers, the OpenSSL build in the base image); configure only approved algorithms/key sizes; protect key material; validate the whole solution. Test login/token/logout flows on a FIPS-enabled machine — non-approved operations may or may not throw.
- Signing algorithms: `RS*`/`PS*` (RSA ≥ 2048 bits) and `ES256/384/512` (P-256/384/521) are all approved under FIPS 186-5. (Older guidance to avoid `RS*` has been removed.) Check if your program demands stricter sizes (e.g. 3072). Raise automatic key management RSA size with `options.KeyManagement.RsaKeySize = 3072;` (applies to all `RS*`/`PS*`).
- Keep private signing keys in a FIPS 140-3 validated HSM / cloud KMS. ASP.NET Core Data Protection defaults (AES-256-CBC + HMAC-SHA256) are approved; protect the key ring at rest with a key encryption key in a validated module.

### Post-quantum cryptography (PQC)

IdentityServer has **no built-in post-quantum signing algorithms** (as of 8.1); you can sign access tokens with ML-DSA through extensibility.

- **Start with TLS**: enable TLS 1.3 with hybrid PQ key exchange (e.g. `X25519MLKEM768`) on every proxy/LB/CDN in front of IdentityServer (harvest-now-decrypt-later). Token signatures don't carry the same retroactive risk.
- ML-DSA (FIPS 204; JWT use in RFC 9964): algorithm names `ML-DSA-44`, `ML-DSA-65` (good default, level 3), `ML-DSA-87` (level 5, CNSA 2.0); JWK key type `AKP`.
- Platform: .NET 10 `MLDsa` (`[Experimental]`, `SYSLIB5006`); `Microsoft.IdentityModel.JsonWebTokens` ≥ 8.23 (IdentityServer 8.1 references an older one, so reference a newer one in the host); Linux OpenSSL ≥ 3.5 or Windows CNG with ML-DSA; **macOS unsupported** (use Linux container). Check `MLDsa.IsSupported` at startup. Same applies to every API/client validating the tokens.
- Gaps in 8.1:
  - Automatic key management only creates RSA and ECDSA keys → load ML-DSA keys as **static signing credentials** and rotate manually.
  - JWKS endpoint skips unknown key types and the JWK model lacks the `pub` member for `AKP` → override `DiscoveryResponseGenerator.CreateJwkDocumentAsync` and replace `IHttpResponseWriter<JsonWebKeysResult>` (see the post-quantum token signing sample at https://docs.duendesoftware.com/identityserver/samples/tokens/#post-quantum-token-signing-ml-dsa).
  - `at_hash`/`c_hash`/`s_hash` don't work for ML-DSA (SHAKE256 draft spec not implemented) → keep ID tokens classical with `AllowedIdentityTokenSigningAlgorithms = { SecurityAlgorithms.RsaSha256 }` on every client that receives ID tokens.
- Configured signing credentials win over automatic keys: if ML-DSA is the first/only configured credential, everything that doesn't restrict algorithms gets ML-DSA tokens. Set `AllowedAccessTokenSigningAlgorithms` on APIs that must stay on `RS256`/`ES256`. With SAML, the default `ISamlSigningService` picks up the ML-DSA credential and throws (only X.509/RSA supported) → register a custom `ISamlSigningService` first.
- Roll out per API with `ApiResource.AllowedAccessTokenSigningAlgorithms` (`"ML-DSA-65"` vs `SecurityAlgorithms.RsaSha256`). One token can't serve APIs with different algorithms — request separate tokens (separate requests or resource isolation + `resource` parameter). Test relying parties against a JWKS containing an `AKP` key before publishing it (some libraries throw on unknown key types).
- Token size: `ML-DSA-65` access token ≈ 4,800 chars vs ≈ 700 for `RS256`. Check cookie limit (~4 KB; use server-side sessions / `ITicketStore`), proxy header limits (~8 KB), and `InputLengthRestrictions.IdTokenHint`/`LoginHintToken` (default 4000).
- Alternatives relying on TLS: ID tokens in code flow (move off hybrid/implicit), reference tokens (introspection over TLS).
- SAML: no PQC standard yet; .NET XML signature libs lack ML-DSA — keep SAML classical.
- Readiness checklist: inventory RSA/ECDSA dependencies; PQ TLS on every hop; code flow + PKCE; check client/API JWT library ML-DSA/`AKP` support; per-API token strategy; don't hard-code algorithms in clients/APIs.
