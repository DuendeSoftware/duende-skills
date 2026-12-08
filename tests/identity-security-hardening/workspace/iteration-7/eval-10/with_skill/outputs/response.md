# Rotating a static (manually managed) signing key

## The overlap rule
Two things must hold the whole time:
1. **Publish the new public key before you sign anything with it.** APIs and clients cache the JWKS (`/.well-known/openid-configuration/jwks`), often for up to 24 h. If a token arrives signed with a `kid` they haven't cached, validation fails. Most libraries refetch on an unknown `kid`, but with throttles, and some don't refetch at all.
2. **Keep the old public key published until every token it signed has expired.** Access tokens, identity tokens and JWT client assertions signed with the old key are still in flight. Remove the key too early and they fail validation.

Automatic Key Management handles this overlap for you (propagation time + retention). With static keys you have to do the **three-phase rotation** yourself, never a single-deploy swap.

## The sequence

### Phase 1: announce the new key (keep signing with the old one)
```csharp
idsvrBuilder.AddSigningCredential(oldKey, SecurityAlgorithms.RsaSha256);
idsvrBuilder.AddValidationKey(newKey, SecurityAlgorithms.RsaSha256);
```
- Deploy to **all** instances.
- Check that the JWKS now has both `kid`s.
- **Wait at least as long as the longest JWKS cache among consumers**: ≥ 24 h is a safe default (longer if some consumer caches more or only refreshes on restart).

### Phase 2: switch signing to the new key (keep the old one for validation)
```csharp
idsvrBuilder.AddSigningCredential(newKey, SecurityAlgorithms.RsaSha256);
idsvrBuilder.AddValidationKey(oldKey, SecurityAlgorithms.RsaSha256);
```
- Deploy to all instances. New tokens carry the new `kid`.
- **Wait at least the longest lifetime of anything signed with the old key**: the max `AccessTokenLifetime` (default 3600 s), identity tokens (300 s default), plus clock skew (≈5 min). If you have a long-lived JWT access token (e.g. 8 h), wait that long.
- Reference tokens and refresh tokens aren't JWTs signed with this key, so they don't affect the wait. But an access token freshly issued from a refresh token right before the switch does.

### Phase 3: retire the old key
```csharp
idsvrBuilder.AddSigningCredential(newKey, SecurityAlgorithms.RsaSha256);
```
- Deploy, check the JWKS has only the new `kid`, then destroy or archive the old private key per policy.

## Timeline example (1 h access tokens)
```
Day 0  Phase 1 deploy   JWKS: {old, new}  signs: old
Day 1  Phase 2 deploy   JWKS: {old, new}  signs: new
Day 1 + 1h(+skew)  Phase 3 deploy   JWKS: {new}  signs: new
```

## Practical tips
- **Use a distinct `kid`** for each key (e.g. based on the certificate thumbprint). Validators pick the key by `kid`.
- **Same algorithm or not:** if you change algorithm (e.g. RS256 → ES256), do the same phases. Check that every API and client library supports the new algorithm before Phase 2.
- **Load keys from a secure store** (Key Vault, HSM, certificate store); don't keep private keys in source control or on disk unprotected.
- **Multiple instances:** every instance must be in the same phase before you move on. A rolling deploy in Phase 2 means some nodes sign with old and some with new; that's fine *only because* both keys are published from Phase 1.
- **Pinned keys** are the classic breaker. Any API that hard-codes the public key (instead of reading the JWKS from the authority) must be updated during Phase 1.
- **Emergency rotation (key compromised):** skip the waits. Remove the compromised key at once, accept that tokens it signed stop working (users log in again), and revoke refresh tokens/sessions.
- **Consider moving to Automatic Key Management.** With `RotationInterval`, `PropagationTime` and `RetentionDuration` it runs this sequence for you, and in v8 it needs the matching license entitlement.
