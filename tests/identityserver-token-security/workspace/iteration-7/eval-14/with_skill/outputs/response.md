# Post-quantum readiness: ML-DSA token signing in IdentityServer 8.1

## Short answer

**Yes, but not out of the box.** IdentityServer 8.1 has **no built-in post-quantum signing**. You can sign access tokens with **ML-DSA** (FIPS 204; JWT `alg` values `ML-DSA-44`, `ML-DSA-65`, `ML-DSA-87`; JWK `kty` `AKP` per RFC 9964) through IdentityServer's extensibility points. Duende documents this and provides a sample:
- https://docs.duendesoftware.com/identityserver/deployment/post-quantum-cryptography/
- https://docs.duendesoftware.com/identityserver/samples/tokens/#post-quantum-token-signing-ml-dsa

## What to do first: post-quantum TLS

The urgent quantum risk is **"harvest now, decrypt later"**: attackers record encrypted traffic today and decrypt it once quantum computers exist. Tokens, credentials and personal data sent over TLS are exposed to that. **Token signatures** only need to resist forgery **while the token is valid** (minutes to hours), so they're far less urgent.

So start with:
1. **TLS 1.3 with hybrid PQ key exchange** (`X25519MLKEM768`) on everything in front of IdentityServer and your APIs: reverse proxies, load balancers, CDNs, Kestrel where it terminates TLS (OpenSSL 3.5+ / a recent OS).
2. **Crypto inventory and agility**: list where you use RSA/ECDSA (signing keys, client keys, mTLS certificates, SAML), and keep token lifetimes short.
3. Then **pilot ML-DSA** access tokens for selected APIs.

## Requirements for ML-DSA signing

- **.NET 10+** with `System.Security.Cryptography.MLDsa`. It's experimental: suppress `SYSLIB5006`.
- **Platform:** Linux with **OpenSSL 3.5+** or Windows with CNG ML-DSA support. **macOS isn't supported.** Check `MLDsa.IsSupported` at startup.
- **`Microsoft.IdentityModel.JsonWebTokens` 8.23+**. That's newer than the version IdentityServer 8.1 references, so add a direct package reference in the host.

## Gaps you have to fill

1. **Key management:** automatic key management only creates RSA (`RS*`/`PS*`) and ECDSA (`ES*`) keys. Load ML-DSA keys as **static signing credentials** (`AddSigningCredential(...)`) and **rotate them manually** (announce the new key in JWKS before you use it).
2. **Discovery/JWKS:** the JWKS endpoint skips unknown key types, and the JWK model has no `pub` member. Override `DiscoveryResponseGenerator.CreateJwkDocumentAsync` and replace `IHttpResponseWriter<JsonWebKeysResult>` to publish `AKP` keys.
3. **ID tokens:** `at_hash`/`c_hash`/`s_hash` aren't defined for ML-DSA (draft spec, unsupported). Keep ID tokens on a classical algorithm with `Client.AllowedIdentityTokenSigningAlgorithms` (e.g. `RS256`/`PS256`).
4. **Default algorithm:** configured credentials take precedence over automatic keys, so an ML-DSA credential becomes the **default for everything**. Pin per API:
   ```csharp
   new ApiResource("legacy-api") { AllowedAccessTokenSigningAlgorithms = { "RS256" } };
   new ApiResource("pq-api")     { AllowedAccessTokenSigningAlgorithms = { "ML-DSA-65" } };
   ```
   One token can't serve APIs that require different algorithms. Request separate tokens, or use resource isolation (RFC 8707, Standard/Advanced).
5. **SAML:** the default `ISamlSigningService` throws on a non-RSA/X.509 credential. Register a custom one before you add an ML-DSA credential. SAML has no PQC standard yet.
6. **Size:** an `ML-DSA-65` access token is about **4,800 characters**, compared with about 700 for RS256. Watch cookie (~4 KB) and header (~8 KB) limits on proxies and servers, and raise `InputLengthRestrictions.IdTokenHint` / `LoginHintToken` (default 4000) if needed.
7. **Relying parties:** first test every API and client library against a JWKS that **contains an `AKP` key**. Some libraries throw on unknown key types, which would break even classical validation. Reference tokens, or ID tokens from the authorization code flow over PQ TLS, are alternatives.

## Suggested roadmap

1. Now: PQ hybrid TLS everywhere, a crypto inventory, short token lifetimes.
2. Test RP compatibility with an `AKP` key in JWKS (staging).
3. Pilot: an ML-DSA static credential on Linux/OpenSSL 3.5 or Windows, the JWKS overrides, `AllowedAccessTokenSigningAlgorithms = { "ML-DSA-65" }` for one API, ID tokens kept classical.
4. Wait for IdentityServer's built-in support and the standards (ML-DSA in JOSE and OIDC hashes) to mature before you roll out widely.

Note: a FIPS posture comes from the OS cryptographic module. IdentityServer has no "FIPS mode" setting.
