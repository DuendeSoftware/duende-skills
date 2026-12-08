# Database migrations from IdentityServer4 v4 to Duende IdentityServer v7

First update packages (`Duende.IdentityServer.EntityFramework` 7.x, EF Core 8, `net8.0`) and namespaces. Then create one migration per context:

```bash
dotnet ef migrations add UpdateToDuende_v7_PersistedGrant -c PersistedGrantDbContext -o Migrations/PersistedGrantDb
dotnet ef migrations add UpdateToDuende_v7_Configuration  -c ConfigurationDbContext  -o Migrations/ConfigurationDb
```
Review the generated code, back up the DB, then apply:
```bash
dotnet ef database update -c PersistedGrantDbContext
dotnet ef database update -c ConfigurationDbContext
```
(or generate idempotent scripts with `dotnet ef migrations script --idempotent` for DBA review).

## PersistedGrantDbContext (operational)
New tables:
- **Keys** – automatic signing key management (Id, Version, Created, Use, Algorithm, IsX509Certificate, DataProtected, Data).
- **ServerSideSessions** – server-side sessions (Id, Key, Scheme, SubjectId, SessionId, DisplayName, Created, Renewed, Expires, Data).
- **PushedAuthorizationRequests** – PAR (Id, ReferenceValueHash, ExpiresAtUtc, Parameters).

Changes to existing tables:
- **PersistedGrants**: new `ConsumedTime` column; adds an `Id` (bigint identity) primary key instead of `Key`, `Key` becomes nullable with a unique index.
- **DeviceCodes**: index changes.
- New indexes (e.g. on `ConsumedTime`, `Expiration`).

## ConfigurationDbContext
New tables:
- **IdentityProviders** – dynamic external providers (Scheme, DisplayName, Enabled, Type, Properties, Created, Updated, LastAccessed, NonEditable).

New columns on **Clients**: `RequireRequestObject`, `CibaLifetime`, `PollingInterval`, `CoordinateLifetimeWithUserSession`, `InitiateLoginUri`, `DPoPValidationMode`, `DPoPClockSkew`, `RequireDPoP`, `RequirePushedAuthorization`, `PushedAuthorizationLifetime`.
New columns on **ApiScopes** / **IdentityResources** etc.: `Created`, `Updated`, `LastAccessed`, `NonEditable` where missing; **ApiResources** `RequireResourceIndicator`; **ClientRedirectUris**/**ClientCorsOrigins** column length changes (e.g. 400 → 2000 for redirect URIs).

Also check: unique indexes added (e.g. on `ApiScopeClaims`, `ClientScopes`) can fail if duplicate rows exist — clean data first.

## Tips
- The `PersistedGrants` PK change rebuilds the table; on large tables, clean up expired grants first and run during a maintenance window.
- Run in staging against a copy of production first.
- Enable `EnableTokenCleanup` in the operational store.
