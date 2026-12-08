# Upgrading to IdentityServer 8.1 (EF operational store, server-side sessions, 3 nodes, custom session store)

## 1. Schema migration (EF operational store)
8.1 adds optimistic concurrency to server-side sessions, so the `ServerSideSessions` table needs a new **`Version`** column.

```bash
dotnet ef migrations add IdentityServer81 -c PersistedGrantDbContext -o Migrations/PersistedGrantDb
dotnet ef database update -c PersistedGrantDbContext
```

Without this column, reading and deleting sessions fails, and new sign-ins don't save a session.

## 2. No rolling upgrade
Old and new nodes can't share the store during the switch. **Stop all 3 nodes, migrate, then start them all on 8.1.** Plan a short maintenance window.

## 3. Custom `IServerSideSessionStore` changes
- **`UpdateSessionAsync` now returns `Task<bool>`.** It must atomically check that the stored `Version` matches the incoming one, write the update and increment the version.
  - Return `false`, without writing, if the version changed or the session was removed.
  - Treat `Version == 0` as "skip the check".
  - In SQL, use `UPDATE ... SET ..., Version = Version + 1 WHERE Key = @k AND Version = @v` and check the number of affected rows.
- **Persist `Version`** on create, and return it on every read.
- **`GetAndRemoveExpiredSessionsAsync`** must return only the sessions *this call* actually deleted. With 3 nodes, a session another node already removed must not be returned. Otherwise you get duplicate token revocations and back-channel logouts.

```csharp
public async Task<bool> UpdateSessionAsync(ServerSideSession session, CancellationToken ct = default)
{
    if (session.Version == 0) { await WriteUnconditionally(session, ct); return true; }
    var rows = await _db.ExecuteAsync(
        "UPDATE Sessions SET Ticket=@Ticket, Renewed=@Renewed, Expires=@Expires, Version=Version+1 " +
        "WHERE [Key]=@Key AND Version=@Version", session);
    return rows == 1;
}
```

What IdentityServer does with a `false` result:
- If the renewal it rejected only moved the issue or expiry times, it skips the write and logs at debug level.
- Any other change that's rejected throws an exception.
- A token request that loses a race to extend the session still succeeds.

## 4. Multi-node requirements
- **Shared Data Protection keys**: all nodes must read session tickets, so persist the keys (database, Redis or blob storage) under one application name.
- **Shared operational store**: all nodes must use the same database or store.
- **Expired-session cleanup**: if you register Spaces, cleanup is coordinated by a lease (`ServerSideSessions.Lease`) so only one node runs it. Otherwise each node runs it, staggered by `FuzzExpiredSessionRemovalStart = true`. Either way, your store's atomic remove keeps it safe.

## 5. Behavioural changes to review
- **Session replacement**: when a session key is reused by another user, 8.1 revokes only the grants of clients with coordinated lifetimes (`CoordinateLifetimeWithUserSession` or the global option), plus grants of clients that no longer exist. Other clients' grants, e.g. `offline_access` clients without coordination, survive. Customize this with `ISessionReplacementService`.
- **Duende Storage**: if you ever move to it, the cleanup job is replaced by Duende Storage's purge, and the `RemoveExpiredSessions*` options stop having any effect.
- **Dynamic providers with Spaces**: register them through `AddDynamicProvider`, and don't replace `IOptionsMonitorCache`.

## Checklist
1. Update the packages to 8.1 (`Duende.IdentityServer` and `Duende.IdentityServer.EntityFramework`).
2. Update the custom store: `Task<bool>` update with compare-and-increment, persist `Version`, and an atomic `GetAndRemoveExpiredSessionsAsync`.
3. Add and apply the EF migration (`Version` column).
4. Stop all nodes, deploy 8.1 everywhere, then start them.
5. Verify that Data Protection keys and the database are shared, then smoke-test sign-in, refresh, logout and expiry cleanup.
