# Signing tokens with ML-DSA in IdentityServer

**Short answer:** IdentityServer has **no built-in post-quantum signing algorithms** (as of 8.1). You *can* sign **access tokens** with ML-DSA through extensibility, but there are gaps to work around. Start with post-quantum TLS first.

## Step 0: start with TLS
Enable TLS 1.3 with hybrid post-quantum key exchange (`X25519MLKEM768`) on every proxy, load balancer and CDN in front of IdentityServer. This addresses the real "harvest now, decrypt later" risk. Token signatures don't carry the same retroactive risk.

## ML-DSA basics
- FIPS 204; JWT use is defined in RFC 9964. Algorithm names: `ML-DSA-44`, `ML-DSA-65` (a good default, security level 3), `ML-DSA-87` (level 5, CNSA 2.0).
- The JWK key type is `AKP`.

## Platform requirements
- **.NET 10** `MLDsa` API. It is `[Experimental]`, so suppress `SYSLIB5006`.
- `Microsoft.IdentityModel.JsonWebTokens` **≥ 8.23**. IdentityServer 8.1 references an older version, so add a direct newer reference in the host.
- Linux with **OpenSSL ≥ 3.5**, or Windows CNG with ML-DSA support. **macOS is unsupported**, so develop in a Linux container.
- Check `MLDsa.IsSupported` at startup.
- Every API and client that validates these tokens has the same requirements.

## Gaps in 8.1 and how to work around them
1. **Automatic key management only creates RSA and ECDSA keys.** Load ML-DSA keys as **static signing credentials** (`AddSigningCredential`) and rotate them manually.
2. **The JWKS endpoint skips unknown key types**, and the JWK model has no `pub` member for `AKP`. Override `DiscoveryResponseGenerator.CreateJwkDocumentAsync` and replace `IHttpResponseWriter<JsonWebKeysResult>`. The post-quantum signing sample shows how: https://docs.duendesoftware.com/identityserver/samples/tokens/#post-quantum-token-signing-ml-dsa
3. **`at_hash`/`c_hash`/`s_hash` don't work with ML-DSA**, because the SHAKE256 draft isn't implemented. Keep **ID tokens classical** on every client that receives them.

## Configuration sketch
```csharp
#pragma warning disable SYSLIB5006
if (!MLDsa.IsSupported) throw new PlatformNotSupportedException("ML-DSA not available");

var idsvr = builder.Services.AddIdentityServer();

// Keep a classical key too (automatic key management or a static RSA key) for ID tokens and classical APIs
idsvr.AddSigningCredential(LoadRsaKey(), SecurityAlgorithms.RsaSha256);
idsvr.AddSigningCredential(LoadMlDsaKey() /* static, rotated manually */, "ML-DSA-65");

// Per-API rollout
new ApiResource("pq-api")      { Scopes = { "pq.read" },  AllowedAccessTokenSigningAlgorithms = { "ML-DSA-65" } };
new ApiResource("legacy-api")  { Scopes = { "legacy" },   AllowedAccessTokenSigningAlgorithms = { SecurityAlgorithms.RsaSha256 } };

// Every client that receives ID tokens
new Client { /* ... */ AllowedIdentityTokenSigningAlgorithms = { SecurityAlgorithms.RsaSha256 } };
```

- **Configured credentials win over automatic keys.** If ML-DSA is the first or only configured credential, anything that doesn't restrict its algorithms gets ML-DSA tokens. Set `AllowedAccessTokenSigningAlgorithms` on every API that must stay on `RS256`/`ES256`.
- **One token can't serve APIs that need different algorithms.** Request separate tokens, either with separate requests or with resource isolation and the `resource` parameter.
- **SAML:** the default `ISamlSigningService` picks up the ML-DSA credential and throws, because it only supports X.509/RSA. Register a custom `ISamlSigningService` first. SAML itself should stay classical, since there's no PQC standard and .NET XML signatures don't support ML-DSA.

## Token size
An `ML-DSA-65` access token is about 4,800 characters, against about 700 for `RS256`. Check these limits:
- Cookies (~4 KB): use server-side sessions or an `ITicketStore`.
- Proxy header limits (~8 KB).
- `InputLengthRestrictions.IdTokenHint` and `LoginHintToken` (default 4000).

## Alternatives that rely on TLS
- ID tokens over the back channel with code flow (move off hybrid/implicit).
- Reference tokens with introspection over PQ TLS.

## Readiness checklist
- Inventory your RSA/ECDSA dependencies.
- PQ TLS on every hop.
- Code flow + PKCE.
- Check that client and API JWT libraries support ML-DSA/`AKP`. **Test them against a JWKS containing an `AKP` key before you publish it**, because some libraries throw on unknown key types.
- Settle the per-API token strategy.
- Don't hard-code algorithms in clients or APIs.

Docs: https://docs.duendesoftware.com/identityserver/deployment/post-quantum-cryptography/
