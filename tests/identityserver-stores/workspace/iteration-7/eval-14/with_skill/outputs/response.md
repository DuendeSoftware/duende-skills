# `IServerSideSessionStore` changes in 8.1: optimistic concurrency

In 8.1, session updates became concurrency-aware, and your custom store must implement that contract or concurrent renewals will overwrite each other (last write wins):

1. **`UpdateSessionAsync` now returns `Task<bool>`** (was `Task`).
2. **`ServerSideSession` has a new `int Version` property.**
3. Paging: `QueryResult<T>` gained `PreviousToken`, and `HasPrevResults` was renamed `HasPreviousResults`.
4. The EF operational store added a non-null `Version` column (default `1`) to `ServerSideSessions` — if you use EF anywhere, add a migration.

## Required semantics of `UpdateSessionAsync`

- Atomically compare the incoming `session.Version` with the stored version.
- If equal: save the session, **increment** the stored version, return `true`.
- If different (someone else updated it), or the session no longer exists: **don't write and don't recreate it**; return `false`. IdentityServer then reloads/handles the conflict.
- `Version == 0` means "no check" — just write (and still return `true`).

The comparison and write must be a single atomic operation (conditional UPDATE, ETag, Lua script, etc.) — a read-then-write in two steps reintroduces the race.

## Example (SQL via EF Core / Dapper style)

```csharp
public async Task<bool> UpdateSessionAsync(ServerSideSession session, CancellationToken ct = default)
{
    int rows;
    if (session.Version == 0)
    {
        rows = await _db.Database.ExecuteSqlInterpolatedAsync($@"
            UPDATE ServerSideSessions
               SET Renewed = {session.Renewed}, Expires = {session.Expires},
                   Data = {session.Data}, SessionId = {session.SessionId},
                   DisplayName = {session.DisplayName}, Version = Version + 1
             WHERE [Key] = {session.Key}", ct);
    }
    else
    {
        rows = await _db.Database.ExecuteSqlInterpolatedAsync($@"
            UPDATE ServerSideSessions
               SET Renewed = {session.Renewed}, Expires = {session.Expires},
                   Data = {session.Data}, SessionId = {session.SessionId},
                   DisplayName = {session.DisplayName}, Version = Version + 1
             WHERE [Key] = {session.Key} AND Version = {session.Version}", ct);
    }

    return rows == 1; // 0 => version changed or session deleted: do NOT insert
}
```

Also:
- `CreateSessionAsync`: persist with an initial version (e.g. `1`); `GetSessionAsync`/queries must return the stored `Version` so the next update compares correctly.
- Redis example: use a Lua script or `WATCH`/transaction that checks a `version` hash field before `HSET` + `HINCRBY`.
- Don't "upsert" on update — recreating a session that was deleted (logout, expiry) resurrects it.
- Register as before: `.AddServerSideSessions<YourCustomSessionStore>()`.
