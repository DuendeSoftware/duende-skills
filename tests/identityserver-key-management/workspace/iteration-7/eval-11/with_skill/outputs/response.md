# Responding to a leaked signing key (automatic key management, 4 instances)

Act right away. Don't wait for the normal rotation schedule. Unlike routine rotation, you **don't** keep the compromised key around for validation.

## 1. Contain: create a new key and remove the compromised one

1. **Find the compromised key's `kid`** in `/.well-known/openid-configuration/jwks` and in the key store (`Keys` table for EF, or the `keys` folder / `KeyPath` for the file system).
2. **Delete it from the store.** Retired keys stay published for `RetentionDuration`, and announced keys get promoted, so just "retiring" it isn't enough. Delete the record:
   ```sql
   DELETE FROM Keys WHERE Id = '<compromised-kid>';
   ```
   (For a file store: delete `is-signing-key-<kid>.json` from the shared folder.)
3. **Make sure a new signing key exists.** If the deleted key was the active signing key and there's no usable announced key, automatic key management creates a new one on the next request. If an announced key exists that was created **after** the leak and in the same store, it can take over. If you're unsure, delete all keys from that period so new keys are created.
4. **Restart all 4 instances.** Each one caches keys for `KeyManagement.KeyCacheDuration` (24 hours by default). Without a restart, nodes keep signing with, and publishing, the old key. Restart them together, or at least promptly.
5. **Check every instance separately** (by calling each node directly, past the load balancer): its JWKS must **not** contain the old `kid`, all 4 must publish the same new key, and new tokens carry the new `kid`. With four nodes, two can create keys at the same time. Before 8.1, or without Duende Storage or Spaces, creation is only locked per process, so check that all nodes publish the same key set. A different JWKS per node is a sign of such a race.

Note: a new key skips the normal `PropagationTime`. Clients and APIs with a cached JWKS will see an unknown `kid`. Most libraries re-fetch JWKS on an unknown `kid`. For others, reset their caches (step 4).

## 2. Accept that tokens become invalid and revoke grants

- All tokens signed with the compromised key no longer validate. Users may need to sign in again.
- **Revoke refresh tokens and persisted grants** issued before the removal. If you don't know how long the key was exposed, revoke **all** active grants (for example clear `PersistedGrants`, or use `IPersistedGrantService` / `IRefreshTokenStore` selectively). Server-side sessions can be ended too.

## 3. Notify

- Client applications and APIs that cache JWKS: ask them to refresh, or restart them.
- SAML SPs with a statically configured IdP certificate: give them the new certificate (from IdP metadata).
- Your internal security team or incident process.

## 4. Investigate

- Find out how the key leaked: the key store (database, file share), **Data Protection keys** (signing keys are encrypted with Data Protection, so a leak usually means both, or the store plus the DP keys, were exposed), backups, logs, or `DataProtectKeys = false`.
- If the Data Protection key ring may be compromised too, rotate it as well. Revoke or replace the protection certificate or Key Vault key, then create new DP keys. Old DP keys are needed to read existing protected data, so plan this carefully.
- Review access rights to the `Keys` table, the file share and the DP storage.

## 5. Backups

- Treat **backups** that contain the compromised key as compromised. Purge the key from them, or don't restore them, so a restore doesn't bring it back.
- Backups of automatic signing keys only work together with the **matching Data Protection keys** and the **same application name** (`SetApplicationName`). Back up and restore both together.

## 6. Afterwards

- Check that shared Data Protection is set correctly (shared store, `ProtectKeysWith...`, fixed application name) for all 4 instances.
- Consider a shorter `KeyCacheDuration` so you can react faster next time. Write down the restart procedure for all instances in your runbook.
