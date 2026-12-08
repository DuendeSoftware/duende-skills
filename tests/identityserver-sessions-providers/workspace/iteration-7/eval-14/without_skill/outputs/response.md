# Upgrading to IdentityServer 8.1 (EF operational store, server-side sessions, 3 nodes, custom session store)

I can't confirm every 8.1-specific breaking change from memory, so check the official 8.0→8.1 upgrade guide and release notes. This is the checklist I'd follow.

## 1. Packages
Update `Duende.IdentityServer`, `Duende.IdentityServer.EntityFramework` (and `.Storage`) to 8.1.x together. Keep EF Core and SQL Server provider versions aligned with your target framework.

## 2. Database schema
Minor releases sometimes add columns or indexes to the operational store, for example on `ServerSideSessions` or `PersistedGrants`. Generate a migration and review it:

```bash
dotnet ef migrations add IdentityServer81 -c PersistedGrantDbContext -o Data/Migrations/Operational
dotnet ef migrations script -c PersistedGrantDbContext --idempotent -o is81.sql
```

Apply the migration **once**, from a deployment step and not from every node at startup. Make it backward compatible, adding only nullable columns or columns with defaults, so you can roll the 3 nodes one at a time.

## 3. Custom `IServerSideSessionStore`
- Recompile against 8.1 and fix any interface changes. New members, changed signatures, `CancellationToken` parameters, or new properties on `ServerSideSession`, `SessionFilter` or `SessionQuery` are all possible in a minor release.
- If `ServerSideSession` gained fields, persist and map them in your store.
- Check that `GetAndRemoveExpiredSessionsAsync` is safe when several nodes run it at once. Use atomic delete-and-return semantics, so two nodes don't both process the same expired session and send duplicate back-channel logouts.
- Register it the same way: `.AddServerSideSessions<MyStore>()`.
- If you use both the EF operational store and a custom session store, make sure your registration comes last so it isn't overridden.

## 4. Multi-node concerns
- **Data protection**: all 3 nodes must share keys and the application name, for example `PersistKeysToDbContext` or another shared store with `SetApplicationName`. Otherwise tickets in the session store can't be read across nodes.
- **Signing keys**: automatic key management needs a shared key store, which is the EF operational store's `Keys` table, plus the shared data protection.
- **Background jobs**: token cleanup and expired session cleanup run on every node. Turn on `FuzzExpiredSessionRemovalStart` (and fuzz token cleanup), or enable cleanup on only one node.
- **Caching**: if you use distributed caching or the configuration store cache, make sure the cache is shared, or accept the stale windows on each node.

## 5. Options and behavior
- Review any new or renamed options in `IdentityServerOptions.ServerSideSessions` and `Authentication`, such as session coordination and back-channel logout on expiry, and check their defaults.
- Retest logout, back-channel logout, `ISessionManagementService` queries and revocation, and refresh with `CoordinateLifetimeWithUserSession`.

## 6. Rollout
1. Back up the database.
2. Apply the schema migration (it should be backward compatible).
3. Rolling-deploy the nodes one at a time, and watch the logs for data protection or deserialization errors.
4. Smoke-test sign-in, SSO across nodes, logout and session cleanup.
5. Check that your license covers 8.1 and the features you use.
