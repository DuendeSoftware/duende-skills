# Post-quantum readiness: ML-DSA signing in IdentityServer 8.1

## Short answer
Not for production access tokens yet. ML-DSA (FIPS 204) is standardized, and .NET 10 includes `System.Security.Cryptography.MLDsa` (marked experimental / platform-dependent, needing a recent OpenSSL 3.5+ or Windows with PQC support). But the JOSE side isn't ready:
- JWS algorithm identifiers for ML-DSA (`ML-DSA-44/65/87`) are still in IETF draft (draft-ietf-cose-dilithium / JOSE PQC).
- `Microsoft.IdentityModel.Tokens` does not support ML-DSA signing keys, so IdentityServer's automatic key management and JWT pipeline can't issue ML-DSA tokens out of the box. I'm not aware of IdentityServer 8.1 adding it; check the release notes.
- Almost no APIs, gateways or client libraries can verify ML-DSA JWTs, and the signatures are large (2.4–4.6 KB), which bloats tokens and headers.

Also, the quantum threat to signatures is about future forgery, not "harvest now, decrypt later" — tokens are short-lived, so signature migration is less urgent than TLS key exchange.

## What to do first
1. **Inventory crypto**: signing keys/algorithms (RS256, PS256, ES256), client auth (shared secrets, private_key_jwt, mTLS), Data Protection, TLS.
2. **Get crypto agility**: use automatic key management, support multiple signing algorithms, make APIs fetch keys from JWKS rather than pinning, and verify that downstream consumers honor `alg`/`kid`.
   ```csharp
   builder.Services.AddIdentityServer(options =>
   {
       options.KeyManagement.Enabled = true;
       options.KeyManagement.RotationInterval = TimeSpan.FromDays(30);
       options.KeyManagement.SigningAlgorithms =
       [
           new SigningAlgorithmOptions(SecurityAlgorithms.RsaSsaPssSha256),
           new SigningAlgorithmOptions(SecurityAlgorithms.EcdsaSha256)
       ];
   });
   ```
3. **Protect transport now**: enable hybrid PQ key exchange (X25519MLKEM768) on TLS terminators/load balancers — this addresses harvest-now-decrypt-later for tokens and credentials in transit.
4. **Shorten token lifetimes** and sender-constrain tokens (DPoP/mTLS), reducing the value of any forged/stolen token.
5. **Symmetric stuff is fine**: AES-256 and SHA-256/384 remain adequate; ensure Data Protection uses AES-256.
6. **Track standards and vendor support** (IETF JOSE/COSE ML-DSA, Microsoft.IdentityModel, Duende roadmap) and prototype in a lab: a custom `ISigningCredentialStore` with an ML-DSA key once a JWT library supports it, with a test API verifying it.
7. Plan a hybrid/dual-signing transition later; avoid shipping a homegrown ML-DSA JWT format to production.
