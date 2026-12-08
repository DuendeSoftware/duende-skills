# EF Core stores with Spaces

## Can we keep the EF Core configuration and operational stores?

**No.** The EF Core stores (`AddConfigurationStore` and `AddOperationalStore` from `Duende.IdentityServer.EntityFramework`) are **not space-aware**. If you register them together with `AddSpaces`, the host **fails at startup with an `OptionsValidationException`**.

Spaces are built on **Duende Storage pools**. Each space maps to a numeric pool in the same database, the default space uses pool `0`, and space definitions live in a reserved management pool. Switch to the Duende Storage adapters:

```bash
dotnet add package Duende.Storage.SqlServer   # or .Sqlite / PostgreSQL
```

```csharp
builder.Services.AddIdentityServer()
    // .AddConfigurationStore(...)   // remove the EF Core stores
    // .AddOperationalStore(...)
    .AddServerSideSessions()
    .AddStorage(s => s.AddSqlServer(o => o.ConnectionString = cs))
    .AddConfigurationStorage()
    .AddOperationalStorage()
    .AddSpaces();

var app = builder.Build();
await app.Services.GetRequiredService<IStorageInstanceSchema>().MigrateAsync(CancellationToken.None); // dev only; in production migrate as a deployment step
app.UseForwardedHeaders();
app.UseSpaceResolution();
app.UseRouting();
app.UseIdentityServer();
```

Plan the migration:

1. Export your existing clients, resources, scopes and identity providers from the EF Core tables.
2. Import them into Duende Storage. Rows with no space go to the default space (pool 0); tenant-specific rows go into each space using `ISpaceContextAccessor.SetSpace(spaceId)`.
3. Grants and sessions can usually be allowed to expire, meaning users sign in again, or you can migrate them the same way.
4. With `AddOperationalStorage()`, signing keys are stored per space. New keys will be generated, so publish them through discovery before you switch over.

## Renaming a space and blocking it temporarily

Both are updates through `ISpaceAdmin`, using optimistic concurrency:

```csharp
var admin = sp.GetRequiredService<ISpaceAdmin>();

var current = await admin.GetAsync(spaceId, ct);
var update = current.Item.ToUpdate();
update.Name = "Acme Corporation";   // rename
update.Enabled = false;             // block temporarily

var result = await admin.UpdateAsync(spaceId, update, current.Version, ct);
if (!result.IsSuccess)
{
    // version_conflict: someone changed the space in the meantime. Fetch it again and retry.
}
```

To unblock it, set `Enabled = true` the same way.

- **Renaming** changes only the display name. Match patterns, the storage pool and the issuer stay the same. To change the URL, update `MatchPatterns`, which changes the issuer, so clients have to be updated. The pool can't be changed after creation.
- **Disabling** keeps all the data. The space stops resolving and returns 404, and `ISpaceStore.TryGetSpace` returns `null`. Because `ISpaceStore` is cached, other nodes may keep serving the space for up to about 30 seconds.
- Don't use **Delete** for a temporary block. Delete is a soft delete that keeps the data and reserves the patterns, and you reverse it with `UndeleteAsync`. Disable is the intended switch for a temporary block.
- Keep `FallbackToDefault = false`, so requests to a disabled space get a 404 rather than reaching the default space.
- Restrict these operations to authorized admins and audit them, because they change a security boundary.
