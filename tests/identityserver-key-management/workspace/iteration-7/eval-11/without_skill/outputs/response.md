# Responding to a leaked signing key (automatic key management, 4 instances)

With a leaked key, an attacker can create tokens that every relying party will accept until that key is removed from JWKS and from the RPs' caches. Speed matters more than smooth rotation.

## 1. Contain
- Find the compromised key's `kid` (JWKS at `/.well-known/openid-configuration/jwks`, and the `Keys` table or key files).
- Work out how it leaked (key store, Data Protection key ring, backups, logs). If the Data Protection keys leaked too, every stored key is exposed. Rotate the Data Protection keys and treat all signing keys as compromised.

## 2. Remove the key and force a new one
Automatic key management only rotates on its schedule, so you have to remove the key manually:
1. Stop or drain all 4 instances, or at least make sure none of them keeps using the cached key.
2. Delete the compromised key from the shared store, e.g. `DELETE FROM Keys WHERE Id = '<kid>'` (EF), or delete the file from the shared key path. Delete any other keys that may be exposed too.
3. Restart **all 4 instances** at once. Each instance caches keys in memory (`KeyCacheDuration`, 24 hours by default), so a single instance left running would keep signing with the leaked key. When the instances start, they find no valid key and create a new one. Use one shared store so they agree on it.
   - Normally a new key waits through `PropagationTime` before it's used. In an emergency, the new key is used immediately, so some RPs with a cached JWKS will reject tokens until they refresh. Accept that outage.
4. If necessary, temporarily shorten `KeyCacheDuration` while you recover.

## 3. Relying parties and APIs
- Make the APIs refresh their JWKS now (restart them or clear the metadata cache). Until they do, they still trust the leaked key and don't know the new one.
- Tokens signed with the leaked key stay valid until they expire. Revoke refresh tokens and persisted grants (`PersistedGrants` table), end sessions, and if needed shorten access token lifetimes or use reference tokens / introspection for a while.

## 4. Afterwards
- Look in logs for tokens with the compromised `kid` that IdentityServer didn't issue.
- Tighten access to the key store and Data Protection keys (encrypt at rest, for example with `ProtectKeysWithAzureKeyVault`/certificate, and use least privilege).
- Write and rehearse a runbook, and think about a shorter `RotationInterval`.
