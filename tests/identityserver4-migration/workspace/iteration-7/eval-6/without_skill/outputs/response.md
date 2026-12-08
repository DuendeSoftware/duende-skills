# Signing keys when migrating off AddDeveloperSigningCredential

`AddDeveloperSigningCredential()` creates an RSA key in `tempkey.jwk` (older IS4 versions: `tempkey.rsa`) in the content root. Your production clients/APIs fetched its public key via discovery (`/.well-known/openid-configuration/jwks`) and cache it. If the key changes abruptly, existing access/id tokens fail validation until caches refresh — and if every instance generated its own file, you already have inconsistency.

## Options in Duende IdentityServer

### 1. Automatic key management (recommended; Business edition+)
Duende creates, rotates and announces keys automatically, storing them in the operational store (`Keys` table) protected with ASP.NET Data Protection. New keys are announced in discovery before being used.

To avoid breaking existing tokens, keep publishing the old key as a **validation key** during the transition:
```csharp
var oldKey = new JsonWebKey(File.ReadAllText("tempkey.jwk"));
builder.Services.AddIdentityServer(options =>
{
    options.KeyManagement.Enabled = true; // default
})
.AddValidationKey(new SecurityKeyInfo
{
    Key = oldKey, SigningAlgorithm = "RS256"
});
```
Remove the validation key after the longest token lifetime + client cache period has passed.

Requires properly configured Data Protection (persisted, shared key ring across instances, e.g. `PersistKeysToDbContext`/Azure Blob + `ProtectKeysWith...`, and a fixed `SetApplicationName`).

### 2. Static key you manage
Load a certificate/key from Key Vault or a secure store:
```csharp
.AddSigningCredential(cert)   // X509Certificate2
.AddValidationKey(oldKey)     // keep the dev key published for a while
```
and disable automatic key management: `options.KeyManagement.Enabled = false`.

### 3. Keep the existing key temporarily
You can load the existing `tempkey.jwk` via `AddSigningCredential(new JsonWebKey(...), "RS256")` so nothing changes at cutover, then rotate in a planned way. Don't keep a dev key long-term (it's stored unencrypted on disk).

## Rollover plan
1. Phase 1: add new key as validation-only (announced in JWKS), still sign with old key. Wait for clients' JWKS caches to refresh (default often 24h).
2. Phase 2: sign with the new key, keep old as validation key.
3. Phase 3: after max token lifetime, remove the old key.
Automatic key management does phases 1–3 for you for its own keys; you only need `AddValidationKey` for the legacy one.

Also: remove `tempkey.jwk` from source control/deployment artifacts after migration, and verify APIs don't pin the `kid`.
