# EF Core migrations: IdentityServer4 v4 → Duende IdentityServer

You need a new migration for **each** of the two IdentityServer DbContexts.

## 1. Update packages and the framework
v7 → `net8.0`, `Duende.IdentityServer.EntityFramework` 7.x, EF Core 8. v8 (latest) → `net10.0`, 8.1.*, EF Core 10. Change the namespaces as well (`IdentityServer4.EntityFramework.*` → `Duende.IdentityServer.EntityFramework.*`).

## 2. Create the migrations
```bash
dotnet ef migrations add UpdateToDuende -c PersistedGrantDbContext \
    -o Data/Migrations/IdentityServer/PersistedGrantDb

dotnet ef migrations add UpdateToDuende -c ConfigurationDbContext \
    -o Data/Migrations/IdentityServer/ConfigurationDb
```

## 3. Review the generated migrations, then apply them
```bash
dotnet ef database update -c PersistedGrantDbContext
dotnet ef database update -c ConfigurationDbContext
```
Back up the database first. Stop all instances before you migrate a shared database (no rolling upgrade). Alternatively, generate idempotent scripts with `dotnet ef migrations script --idempotent` and have a DBA apply them.

## What changes compared to IdentityServer4 v4

### PersistedGrantDbContext (operational)
- **`Keys`**: new table for automatic signing-key management, which stores the data-protected keys.
- **`ServerSideSessions`**: new table for server-side sessions (Key, Scheme, SubjectId, SessionId, DisplayName, Created, Renewed, Expires, Data). In 8.1 it also gets a `Version` int column (NOT NULL, default 1) for optimistic concurrency.
- **`PushedAuthorizationRequests`**: new table for PAR (ReferenceValueHash, ExpiresAtUtc, Parameters).
- 8.x also adds the SAML state tables (`SamlSigninStates`, `SamlLogoutSessions`, ...). They're only used if you enable the SAML IdP feature.
- `PersistedGrants`/`DeviceCodes` already had `ConsumedTime`, `Description` and `SessionId` in v4. Duende adds or adjusts indexes, for example on `ConsumedTime`.

### ConfigurationDbContext
- **`IdentityProviders`**: new table for dynamic (database-driven) OIDC external providers.
- **New `Clients` columns**:
  - `CoordinateLifetimeWithUserSession`
  - `InitiateLoginUri`
  - DPoP: `RequireDPoP`, `DPoPValidationMode`, `DPoPClockSkew`
  - PAR: `RequirePushedAuthorization`, `PushedAuthorizationLifetime`
  - CIBA: `CibaLifetime`, `PollingInterval`
  - 8.1: `MaxPrivateKeyJwtLifetime` (nullable int)
- **`ApiResources.RequireResourceIndicator`** (resource indicators / audience isolation)
- **`ApiScopes`** gain `Created`/`Updated`/`LastAccessed`/`NonEditable` columns, `IdentityResources`/`ApiResources` get timestamp columns, and unique indexes are added on child tables (for example ClientId+RedirectUri, ClientId+Scope).
- `ClientRedirectUris.RedirectUri` / `ClientPostLogoutRedirectUris` shrink from **2000 to 400 characters** so the unique index fits. Check that you don't have longer values, or that migration will fail or truncate them.
- 8.x adds the `Saml*` configuration tables (only needed for the SAML IdP feature).

Always read the generated `Up()` method. It should contain only `CreateTable`, `AddColumn`, `CreateIndex` and `AlterColumn`. You shouldn't see any drops of tables that hold data. The full list is in the official IdentityServer4 → Duende upgrade guide.

## Registration note (8.1)
Use `AddEntityFrameworkConfigurationStore`/`AddEntityFrameworkOperationalStore`. `AddConfigurationStore`/`AddOperationalStore` are obsolete and fail builds that treat warnings as errors.

## If you start from v3
First do the v3 → v4 migration with the data-preserving delta SQL script (table renames such as `ApiClaims` → `ApiResourceClaims`, plus the `ApiResourceScopes` join table). Don't let the auto-generated EF migration drop those tables.
