# Key creation coordination across 3 nodes (IdentityServer 8.1, EF signing key store)

## How it works
- Each node runs the key manager on its own. When it needs keys (on startup, when its cache expires after `KeyCacheDuration`, or when the active key is close to rotation), it loads all keys from the shared `ISigningKeyStore`, here EF (`Keys` table).
- If no usable key exists, or the next key hasn't been created early enough (within `PropagationTime` before rotation), the node creates one. To stop several nodes from doing this at once, IdentityServer uses a **lock**. Older versions use an in-process `ISigningKeyProtector`/`IConcurrencyLock` that only covers one process. With a distributed store in newer versions (Duende Storage), the lock can be shared across nodes. After it takes the lock, the node reloads the store and only creates a key if one is still needed.
- After it creates a key, the node writes it to the shared store, encrypted with ASP.NET Data Protection. The other nodes pick it up the next time they reload their cache.
- If two nodes do create keys at the same time, the key manager is designed to cope: when keys are created close together, nodes deterministically pick the same one (for example the oldest), so they converge. The extra key is just published and eventually retired.

## What can still go wrong
1. **Data Protection isn't shared.** If the nodes don't share a key ring and `ApplicationName`, they can't decrypt each other's keys ("key not found in key ring"). Each node then creates its own key, and tokens fail validation depending on which node issued them.
2. **The lock isn't really distributed.** If locking is per process or not configured against the shared store, a race at startup can still create duplicate keys. It's mostly harmless, but you'll see extra keys and log noise.
3. **Cache inconsistency.** Nodes refresh on their own `KeyCacheDuration`, so for a while they can see different key sets. That's safe as long as `PropagationTime` is longer than the key cache duration plus the RPs' JWKS cache time.
4. **Clock skew** between nodes changes when each node thinks a key is active or should rotate. Keep NTP in sync.
5. **Database problems.** If the store is unavailable, nodes can't load or create keys and token issuance fails. Wrong migrations or schema, or a read replica that lags, can cause missing keys or duplicates.
6. **Manually deleting keys** or `DeleteRetiredKeys` combined with a short retention can remove keys that are still needed to validate tokens.
7. **Mixing in static credentials** (`AddSigningCredential`) on only some nodes overrides managed keys inconsistently.
8. **Licensing/configuration drift**: different `KeyManagement` options (algorithms, intervals) on different nodes lead to conflicting decisions. Keep the configuration identical everywhere.

Recommendations: share Data Protection (in the database or blob storage, protected by Key Vault or a certificate), use identical options on every node, monitor the number of keys and key-creation log events, and keep `PropagationTime` > `KeyCacheDuration` + the clients' JWKS cache.
