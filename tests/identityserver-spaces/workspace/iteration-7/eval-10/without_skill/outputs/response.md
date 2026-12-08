# EF Core stores with Spaces; rename and block a space

**Existing EF Core stores:** you can't just drop in the stock `AddConfigurationStore` / `AddOperationalStore` and expect isolation. Those stores and tables have no space or tenant column, so all spaces would share clients and grants. Use the space-aware EF stores that ship with Spaces (or their schema), which add a space key to the tables and filter every query by the current space. For existing data:
1. Add the Spaces EF packages and run migrations. This adds the space ID columns and indexes.
2. Migrate the existing rows into a space (for example the default space, or one per customer).
3. Swap the registrations to the space-aware stores. Keep the same DB if you like.

```csharp
builder.Services.AddIdentityServer()
    .AddSpaces()
    .AddConfigurationStore(o => o.ConfigureDbContext = b => b.UseSqlServer(cs))
    .AddOperationalStore(o => { o.ConfigureDbContext = b => b.UseSqlServer(cs); o.EnableTokenCleanup = true; });
```

Check that token cleanup runs per space, or across all spaces as a system task.

**Rename a space:**
```csharp
var space = await spaceManager.FindByNameAsync("acme");
space.Name = "acme-corp";      // URL segment
space.DisplayName = "Acme Corp";
await spaceManager.UpdateAsync(space);
```
Renaming the URL segment changes the **issuer** (`/t/acme` → `/t/acme-corp`). Existing tokens, client authority settings and redirect URIs break, and path-scoped cookies are lost. Prefer changing only the display name. If you must change the slug, coordinate with the clients and optionally redirect the old path.

**Block temporarily:**
```csharp
space.Enabled = false;   // or spaceManager.DisableAsync(space)
await spaceManager.UpdateAsync(space);
```
A disabled space returns 404/403, and no new tokens or logins are issued. The data is kept, and re-enabling it restores service. If you need an immediate cutoff, also revoke refresh tokens and sessions (or shorten token lifetimes), because self-contained access tokens stay valid until they expire.
