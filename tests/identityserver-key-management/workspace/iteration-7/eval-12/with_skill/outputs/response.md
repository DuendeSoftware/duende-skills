# Key creation across 3 IdentityServer 8.1 nodes (EF signing key store + Duende Storage)

## How creation is coordinated

- **Signing keys live in the EF operational store**, the shared `ISigningKeyStore` that all 3 nodes read from and write to. Each node caches keys for `KeyManagement.KeyCacheDuration` (24 hours by default).
- **Coordination comes from Duende Storage, not from EF.** Since 8.1, the default `IKeyManager` is the internal `DistributedKeyManager`. When Duende Storage's default instance (or Spaces) is registered, it uses a **Storage-backed distributed lock/lease**. Only one node at a time (per space, with Spaces) may create or rotate signing keys while it holds the lease.
- Flow on a node that needs a key (first start, or rotation coming up):
  1. It tries to acquire the distributed lock, waiting up to `KeyManagement.KeyCreationLockTimeout` (default **60 s**, must be > 0; replaces the obsolete `Caching.CacheLockTimeout`).
  2. With the lock: it **re-reads** the store. If another node has already created a usable key, it uses that one. Otherwise it creates the key, saves it to EF, and releases the lock.
  3. On a lock **timeout**: it re-reads the store and uses an existing usable key if one exists. If not, **key retrieval fails** (token requests return errors).
- On top of that come the normal safeguards. `InitializationDuration` (5 minutes) makes nodes re-check the store during the startup period. `PropagationTime` (14 days) makes sure a new key is in JWKS long before it signs, so a node with a stale cache can still find it.
- Without Storage or Spaces, only a **process-local** lock is used. The EF store on its own does **not** coordinate nodes.

## What can still go wrong

1. **Lease expires during creation.** If the node holding the lease stalls (GC pause, slow database, network trouble) and the lease expires, another node can take the lock and create a **second key**. Nodes may then publish **different JWKS** until their caches refresh. Tokens signed by node A might fail at an API that got its JWKS from node B. Watch for this and check JWKS per node.
2. **Lock timeout with no usable key.** If Storage is slow or unreachable, or creation takes longer than `KeyCreationLockTimeout`, and there's no existing key, key retrieval fails. Increase the timeout if needed (always > 0) and monitor whether Storage is available.
3. **Duende Storage isn't actually registered** (or isn't the default instance). Then nodes quietly fall back to the process-local lock, and races at first start or at rotation become possible again.
4. **Data Protection not shared.** Keys in EF are encrypted with Data Protection. Without a shared key ring and the same `SetApplicationName` on all 3 nodes, you get `Error unprotecting key with kid ...` / `key was not found in the key ring`.
5. **Cache staleness.** A node can use a key list up to `KeyCacheDuration` old. That's fine as long as `PropagationTime` is clearly longer. After a manual intervention (such as removing a compromised key) you must **restart all nodes**.
6. **Spaces and custom stores.** With Spaces, a custom `ISigningKeyStore` must partition its keys per space (and treat "no space" as Default). There's no startup check, so a wrong implementation lets spaces share keys. The built-in EF store is fine.
7. **Code that depends on `KeyManager`.** In 8.1 the default `IKeyManager` is `DistributedKeyManager`. If you rely on the public `KeyManager` class, register it explicitly with `services.AddTransient<IKeyManager, KeyManager>()`. You then give up the distributed coordination.
8. **Clock skew between nodes** affects when keys are considered due for rotation or activation. Keep NTP in sync.
9. **Backups and restores.** Restore the EF `Keys` table and the Data Protection keys together, with the same application name.

## Recommendations

- Monitor JWKS per node (call each node directly) to catch diverging key sets.
- Log and alert on lock timeouts and key creation events.
- Keep `PropagationTime` well above both `KeyCacheDuration` and the JWKS cache times of your clients and APIs.
