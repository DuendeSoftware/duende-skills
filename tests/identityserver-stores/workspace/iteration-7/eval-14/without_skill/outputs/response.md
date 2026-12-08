# Concurrent session renewals overwriting each other (custom IServerSideSessionStore)

I can't give you the exact 8.1 interface diff from memory, so compare your implementation against the 8.1 `IServerSideSessionStore` definition and its release notes. The symptom you describe, though, is a classic "last write wins" problem. Newer versions address it with **optimistic concurrency** on session updates.

## What likely changed
- `UpdateSessionAsync` (and possibly the `ServerSideSession` model) now expects the store to detect conflicting writes, for example through a version or concurrency token on the session record. It may also take a `CancellationToken` on each method.
- The built-in EF store does this with a concurrency token on the `ServerSideSessions` table. A custom store that does a blind overwrite (`SET ... WHERE Key = @key`) lets two parallel renewals clobber each other's `Renewed`/`Expires`/`Data`.

## How to fix your store
1. Persist a version (or row version / ETag) with each session.
2. In update, write only if the version still matches, and increment it:

```csharp
public async Task UpdateSessionAsync(ServerSideSession session, CancellationToken ct = default)
{
    var affected = await _db.ExecuteAsync(
        """
        UPDATE ServerSideSessions
        SET Renewed = @Renewed, Expires = @Expires, Data = @Data, Version = Version + 1
        WHERE [Key] = @Key AND Version = @Version
        """,
        new { session.Key, session.Renewed, session.Expires, session.Data, Version = _versionOf(session) });

    if (affected == 0)
    {
        // Someone else updated first: reload, or treat as a benign conflict
        _logger.LogDebug("Concurrent update detected for session {Key}", session.Key);
    }
}
```

For Redis, use `WATCH`/`MULTI` or a Lua compare-and-set. For Cosmos or Mongo, use ETag or version filters.

3. Make sure your `Get*` methods return the version so the caller can round-trip it.
4. Implement every new or changed member that the 8.1 interface adds, such as `CancellationToken` overloads or query/filter changes. Otherwise you'll hit compile errors or default behaviour.

Compare your implementation against the source of the built-in EF `ServerSideSessionStore` in 8.1. It's the reference for the expected semantics.
