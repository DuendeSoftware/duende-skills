# ML-DSA signing in IdentityServer

**Current state:** ML-DSA (FIPS 204, formerly Dilithium) is supported at the crypto level in .NET 10 (`System.Security.Cryptography.MLDsa`), but only where the OS provides it (OpenSSL 3.5+ on Linux, recent Windows builds with CNG PQC support). Check `MLDsa.IsSupported`.

However, the JWT stack isn't fully there:
- JOSE algorithm identifiers for ML-DSA (`ML-DSA-44`, `ML-DSA-65`, `ML-DSA-87`, with `kty: "AKP"`) are defined in an IETF draft and not yet a final RFC.
- `Microsoft.IdentityModel.Tokens` (used by IdentityServer and by APIs via JwtBearer) does not ship ML-DSA support as a built-in `SecurityKey`/`SignatureProvider`, as far as I know.
- IdentityServer's automatic key management supports RSA (RS/PS) and ECDSA (ES) algorithms; I'm not aware of built-in ML-DSA support. Check the Duende release notes for your version.

So: **not out of the box today** in a way that interoperates with typical clients and APIs.

## What you could do
1. **Prepare now (crypto agility):**
   - Use automatic key management or a key store that supports rotation and multiple algorithms, so adding a new algorithm later is config, not code.
   - Make sure APIs validate via the JWKS (`/.well-known/openid-configuration/jwks`) with `kid`, not pinned keys, so new key types are picked up.
   - Keep token lifetimes short; quantum risk for signatures is about future forgery, not harvest-now-decrypt-later, so signature migration is less urgent than TLS key exchange.
   - Enable hybrid PQC TLS (X25519MLKEM768) on your edge/proxies — that's the more immediate win.
2. **Experiment (non-production):** implement a custom `SignatureProvider`/`CryptoProviderFactory` and `SecurityKey` wrapping `MLDsa`, register it as a signing credential (`AddSigningCredential(new SigningCredentials(key, "ML-DSA-65"))`), and publish the public key in JWKS with `kty=AKP`. Every relying API would also need the same custom provider to validate — which is why it's not interoperable yet.
3. **Consider dual-publishing**: keep RS256/ES256 as the default signing algorithm and advertise ML-DSA as an additional algorithm clients can opt into once supported (`AllowedIdentityTokenSigningAlgorithms` per client / `ApiResource.AllowedAccessTokenSigningAlgorithms`).
4. Track Duende IdentityServer and Microsoft.IdentityModel releases for native ML-DSA support and the JOSE RFC finalisation.

```csharp
if (System.Security.Cryptography.MLDsa.IsSupported)
{
    using var key = System.Security.Cryptography.MLDsa.GenerateKey(System.Security.Cryptography.MLDsaAlgorithm.MLDsa65);
    // wrap in a custom SecurityKey + SignatureProvider for experimentation
}
```
