# IdentityServer4 4.1.2 (EF) → latest Duende IdentityServer

## Package & registration changes
- Target framework → `net8.0` (or `net9.0` / `net10.0` depending on latest Duende support).
- `IdentityServer4.EntityFramework` → `Duende.IdentityServer.EntityFramework`
- `IdentityServer4.AspNetIdentity` (if used) → `Duende.IdentityServer.AspNetIdentity`
- EF Core packages → matching version (8.x/9.x).
- Namespaces `IdentityServer4.*` → `Duende.IdentityServer.*`.

Registration is essentially the same:
```csharp
builder.Services.AddIdentityServer(options =>
{
    options.LicenseKey = builder.Configuration["IdentityServer:LicenseKey"];
    // Automatic key management on by default (stored in operational store)
})
.AddConfigurationStore(o => o.ConfigureDbContext = b =>
    b.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly)))
.AddOperationalStore(o =>
{
    o.ConfigureDbContext = b => b.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly));
    o.EnableTokenCleanup = true;
});
// Server-side sessions are OFF unless you call .AddServerSideSessions() – leave it out to keep current behaviour.
```
- Remove `AddDeveloperSigningCredential()` (or keep temporarily) and add `AddValidationKey(oldKey)` to keep old tokens valid during key transition.
- Configure ASP.NET Data Protection (persisted, shared, fixed application name) — key management and grants depend on it.
- Since you don't use server-side sessions, you don't need `AddServerSideSessions()` or a custom `IServerSideSessionStore`; the `ServerSideSessions` table will still be created by the migration but stay empty.

## EF schema changes
Generate migrations rather than hand-writing:
```bash
dotnet ef migrations add Duende -c PersistedGrantDbContext -o Migrations/PersistedGrantDb
dotnet ef migrations add Duende -c ConfigurationDbContext -o Migrations/ConfigurationDb
```

### PersistedGrantDbContext
- **New tables**: `Keys` (signing keys for key management), `ServerSideSessions`, `PushedAuthorizationRequests`.
- **PersistedGrants**: new `Id` bigint identity PK (previously `Key` was PK); `Key` becomes nullable with unique index; `ConsumedTime` column (added in IS4 4.x already — verify) and index on `ConsumedTime`.
- `DeviceCodes`: index updates.

### ConfigurationDbContext
- **New table**: `IdentityProviders` (dynamic providers).
- **Clients** new columns: `RequireRequestObject`, `CoordinateLifetimeWithUserSession`, `CibaLifetime`, `PollingInterval`, `InitiateLoginUri`, `DPoPValidationMode`, `DPoPClockSkew`, `RequireDPoP`, `RequirePushedAuthorization`, `PushedAuthorizationLifetime`.
- **ApiResources** `RequireResourceIndicator`; created/updated/non-editable metadata columns where missing.
- Column length increases (e.g. `ClientRedirectUris.RedirectUri`, `ClientPostLogoutRedirectUris` to 400→2000).
- New unique indexes on several child tables (`ClientScopes`, `ClientGrantTypes`, `ClientRedirectUris`, `ApiResourceScopes`, etc.) — **remove duplicates first** or migration fails.

### Applying
- Back up; test on a prod copy.
- PK change on `PersistedGrants` rebuilds the table: purge expired grants first, run in maintenance window.
- Use `dotnet ef migrations script --idempotent` for DBA review, or `Database.Migrate()` at startup for simple setups.
- New columns have defaults, so existing client rows keep working without data edits.
