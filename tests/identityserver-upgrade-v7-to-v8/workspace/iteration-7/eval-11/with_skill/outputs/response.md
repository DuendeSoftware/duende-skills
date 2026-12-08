# Fixing the 8.1 build errors

## 1. Custom `IServerSideSessionStore`: `UpdateSessionAsync` now returns `Task<bool>`

8.1 adds **optimistic concurrency** to server-side sessions. Every session has a `Version`, which lives in a new `ServerSideSessions.Version` column (`int NOT NULL DEFAULT 1`). Your update has to be an atomic compare-and-swap:

```csharp
public async Task<bool> UpdateSessionAsync(ServerSideSession session, CancellationToken ct)
{
    // Version == 0 → skip the concurrency check (unconditional update)
    if (session.Version == 0)
    {
        var rows = await _db.Sessions.Where(s => s.Key == session.Key)
            .ExecuteUpdateAsync(s => s
                .SetProperty(x => x.Renewed, session.Renewed)
                .SetProperty(x => x.Expires, session.Expires)
                .SetProperty(x => x.Data, session.Ticket)
                .SetProperty(x => x.Version, x => x.Version + 1), ct);
        return rows == 1;
    }

    // Save and increment only if the stored version matches the one submitted
    var updated = await _db.Sessions
        .Where(s => s.Key == session.Key && s.Version == session.Version)
        .ExecuteUpdateAsync(s => s
            .SetProperty(x => x.Renewed, session.Renewed)
            .SetProperty(x => x.Expires, session.Expires)
            .SetProperty(x => x.Data, session.Ticket)
            .SetProperty(x => x.Version, session.Version + 1), ct);

    return updated == 1;   // false = changed or removed in the meantime; nothing was written
}
```

- Return `false` **without writing** if the session was changed or removed.
- Store `Version` and return it from your read methods. Add the column to your own schema, or run the 8.1 EF migration if you're on the Duende EF store.

## 2. Razor page: `HasPrevResults` → `HasPreviousResults`

`QueryResult<T>.HasPrevResults` has been renamed. Its **JSON property name changed too**, so update any JavaScript or API consumers as well.

```cshtml
@* ❌ *@ @if (Model.UserSessions.HasPrevResults) { ... }
@* ✅ *@ @if (Model.UserSessions.HasPreviousResults) { ... }
```

This usually means `Pages/ServerSideSessions/Index.cshtml` from the Quickstart UI templates.

## 3. Warnings-as-errors: `AddConfigurationStore` / `AddOperationalStore` are obsolete

Switch to the new names. The options are the same:

```csharp
builder.Services.AddIdentityServer()
    .AddEntityFrameworkConfigurationStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connStr, sql => sql.MigrationsAssembly(asm));
    })
    .AddEntityFrameworkOperationalStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connStr, sql => sql.MigrationsAssembly(asm));
        options.EnableTokenCleanup = true;
    })
    .AddServerSideSessions();
```

Don't suppress the obsolete warnings (CS0618). Migrate now.

## Don't forget

- Run the 8.1 migrations: `ServerSideSessions.Version` in the operational store and `Clients.MaxPrivateKeyJwtLifetime` in the configuration store.
  ```bash
  dotnet ef migrations add Update_DuendeIdentityServer_v8_1_Sessions -c PersistedGrantDbContext -o Migrations/PersistedGrantDb
  dotnet ef migrations add Update_DuendeIdentityServer_v8_1_Clients  -c ConfigurationDbContext  -o Migrations/ConfigurationDb
  ```
- 8.1 **does not support rolling upgrades**. Back up, stop all instances, migrate, then start 8.1. Downgrading means restoring the backup.
- Other possible errors: `KeyManager` is no longer the default `IKeyManager` (register it yourself if you cast to it). `CacheLockTimeout` is replaced by `KeyManagement.KeyCreationLockTimeout`. Custom `ServerSideTicketStore`, `Caching*Store` and `DataProtectionKeyProtector` subclasses have new constructor parameters. Remove any `Duende.UserManagement*` packages.
