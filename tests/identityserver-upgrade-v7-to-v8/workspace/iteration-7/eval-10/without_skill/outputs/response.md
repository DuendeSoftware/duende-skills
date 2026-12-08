# Rolling upgrade from 8.0 to 8.1 (4 nodes, EF stores, server-side sessions)

8.1 is a minor release, so it's mostly compatible. During a rolling deploy, 8.0 and 8.1 nodes run side by side against the same database and must share state. Plan for that.

1. **Read the 8.1 release notes** for schema changes and breaking changes.
2. **Schema first.** Update packages in a branch, then add EF migrations for `ConfigurationDbContext` and `PersistedGrantDbContext` (the server-side sessions table lives in the operational store). If they're not empty, generate idempotent scripts and apply them **before** you roll any node. Changes must be additive, so 8.0 nodes keep working. If a change is destructive (drop or rename), split it: additive now, cleanup after every node runs 8.1.
3. **Shared Data Protection.** All nodes must share the key ring (for example `PersistKeysToDbContext` or Redis or blob storage, plus `SetApplicationName`). Otherwise cookies, sessions and state break as requests hop between nodes.
4. **Signing keys.** With automatic key management, all nodes must share the signing key store (EF operational store) and data protection. Don't change key-management settings during the roll.
5. **Server-side sessions.** Sessions are serialized into the DB. Check that 8.0 can still read entries written by 8.1, and the other way round. If the format changed, keep sticky sessions on or deploy quickly.
6. **Caches.** If you use a distributed cache (HybridCache with Redis), check that the serialized format is compatible across versions, or use a new key prefix.
7. **Roll out.** Drain one node from the load balancer, upgrade it, run health checks, and return it to the pool. Repeat for each node. Disable startup auto-migration (`Database.Migrate()`) on the nodes so they don't race each other.
8. **Verify.** Test login, token refresh, logout (back-channel), session expiry and the cleanup job. Token cleanup and session cleanup run on each node; the default settings are fine.
9. **Rollback plan.** Because the schema changes are additive, you can roll back to 8.0 binaries without rolling back the DB.
10. Check that your license key is valid for 8.1.
