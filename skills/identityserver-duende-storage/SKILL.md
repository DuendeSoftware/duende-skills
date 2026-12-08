---
name: identityserver-duende-storage
description: "Duende Storage persistence provider for IdentityServer 8.1: AddStorage with SQL Server/PostgreSQL/Oracle/SQLite, AddConfigurationStorage/AddOperationalStorage, multiple storage instances, configuration admin APIs (IClientAdmin etc.), querying (SCIM filter, paging), data extension schemas, schema migration/Duende CLI (migrate/verify), purge options, sharing with User Management and Spaces, and migrating from Entity Framework Core."
invocable: false
---

# Duende Storage

## When to Use This Skill

- Choosing Duende Storage vs Entity Framework Core vs in-memory vs custom stores
- Registering `AddStorage(...)`, `AddConfigurationStorage()`, `AddOperationalStorage()`
- Creating/updating clients, scopes, resources and dynamic providers through admin service APIs
- Adding schema-validated custom properties (data extension schemas) to clients/resources/providers
- Routing configuration / operational / User Management data to separate databases (storage instances)
- Deploying/migrating the Duende Storage schema (including the Duende CLI)
- Querying admin APIs (SCIM filter expressions, sorting, paging), using the Duende CLI (`migrate`/`verify`), choosing a database
- Planning a migration from EF Core stores

## Core Principles

- **Introduced in IdentityServer 8.1** (GA; docs no longer call it preview and installs no longer need `--prerelease`). Admin interfaces only work with Duende Storage: resolving `IClientAdmin` etc. with EF Core or in-memory stores throws `NotSupportedException`.
- **Opt-in, does not replace EF Core.** The EF Core provider (classic tables) stays fully supported. Adopt Duende Storage only for what it adds: supported admin APIs, schema-validated custom properties, consistent querying + optimistic concurrency across databases, storage pools (for Spaces), shared persistence across Duende products (e.g. User Management).
- **`AddStorage(...)` only selects a database provider for an instance.** It does not store anything by itself. Call `AddConfigurationStorage()` and `AddOperationalStorage()` to route data categories to it.
- Store interfaces (`IClientStore`, `IResourceStore`, …) are unchanged: the runtime keeps using the same abstractions.
- Docs (v8.1): [overview](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/), [getting started](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/getting-started/), [databases](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/databases/), [admin APIs](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/admin-apis/), [querying](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/querying/), [schemas](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/schemas/), [CLI](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/duende-cli/), [multiple instances](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/multiple-storage-instances/), [EF migration](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/migrating-from-ef-core/)

## Packages

| Database | Package | Registration |
|----------|---------|--------------|
| SQL Server | `Duende.Storage.MsSql` | `AddMsSql` |
| PostgreSQL | `Duende.Storage.PostgreSql` | `AddPostgreSql` |
| Oracle | `Duende.Storage.Oracle` | `AddOracle` |
| SQLite | `Duende.Storage.Sqlite` | `AddSqlite` (`AddSqliteInMemory()` / `AddSqliteInMemory("name")` for tests) |

SQL Server, PostgreSQL and Oracle are production databases (Oracle: `CreateOracleConnection` returns a *new unopened* connection; call `AddOracle(_ => { })`; set `SchemaName` when connecting as a non-owner). **SQLite is for automated tests/local development only.** `Data Source=:memory:` is unsupported: use `AddSqliteInMemory()`, a new `ServiceProvider` per test, then `MigrateAsync`. Named instances need the resolver overload (e.g. `AddMsSql(sp => sp.GetRequiredKeyedService<CreateSqlConnection>("operational"))`); the options-only overload throws for named instances. Per-database options (schema, versions, logging): [SQL Server](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/databases/sql-server/), [PostgreSQL](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/databases/postgresql/), [Oracle](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/databases/oracle/), [SQLite](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/databases/sqlite/).

```bash
dotnet add package Duende.IdentityServer
dotnet add package Duende.Storage.Sqlite
```

## Registration

```csharp
// Program.cs
using Duende.IdentityServer;
using Duende.Storage.Schema;
using Duende.Storage.Sqlite;

builder.Services
    .AddIdentityServer()
    .AddStorage(storage =>
        storage.AddSqlite(options =>
            options.ConnectionString =
                builder.Configuration.GetConnectionString("IdentityServer")
                ?? throw new InvalidOperationException("IdentityServer connection string is missing.")))
    .AddConfigurationStorage()
    .AddOperationalStorage();

var app = builder.Build();
if (app.Environment.IsDevelopment())
{
    await app.Services.GetRequiredService<IStorageInstanceSchema>().MigrateAsync(CancellationToken.None);
}
app.UseIdentityServer();
```

- `AddConfigurationStorage()` registers `IClientStore`, `IResourceStore`, `IIdentityProviderStore`, `ISamlServiceProviderStore`, `ICorsPolicyService` **and** the configuration admin APIs.
- `AddOperationalStorage()` registers `IPersistedGrantStore`, `IDeviceFlowStore`, `IPushedAuthorizationRequestStore`, `IServerSideSessionStore`, `ISigningKeyStore`, `ISamlSigninStateStore`, `ISamlLogoutSessionStore`. Still call `AddServerSideSessions()` separately to enable server-side sessions.
- Override a single store by registering it **after**: `.AddConfigurationStorage().AddOperationalStorage().AddInMemoryClients(clients)` replaces only the client store.
- SQL Server/PostgreSQL/Oracle use provider-native connection factory / data source registrations (e.g. `NpgsqlDataSource`, `CreateSqlConnection`). Keep credentials in a secret store.

### Purge

A background purge service runs against **every** registered storage instance (enabled by default, hourly). Configure `StoragePurgeOptions` (`EnablePurge = false` when an external job owns cleanup) via `builder.Services.Configure<StoragePurgeOptions>(...)` before `AddOperationalStorage()`; other options in the getting-started docs.

## Schema Deployment

- `IStorageInstanceSchema.MigrateAsync` creates/upgrades the common schema; needs DDL permissions. **Call it at startup only for local dev/tests with one process.** In any shared environment (scale-out, rolling deploys, any provider incl. SQL Server) concurrent migrations are unsafe: run migration once as a separate deployment step (CLI or your own migration tool) before instances start, and grant DDL only to that step. After migrating it verifies the schema and throws on mismatch.
- Other schema APIs: `CheckVersionAsync()` (fail readiness until `IsCompatible`; `0` = never migrated), `VerifySchemaAsync()` (doesn't throw), `BuildMigrationScript(DatabaseSchemaVersion fromVersion)` (`DatabaseSchemaVersion.Zero` = full script; no DB connection).
- `Duende.Cli`: `dotnet tool install --global Duende.Cli` (needs .NET 10 runtime). `duende storage migrate --provider mssql|postgresql|oracle|sqlite [--connection-string] [--schema] [--dry-run]`. **Oracle is now supported** (`--schema IDENTITYSERVER`); SQLite rejects `--schema`. Prefer `DUENDE_STORAGE_CONNECTION_STRING` over `--connection-string`. `duende storage verify` checks version + structure without changes (exit `0` ok, `1` invalid/newer/failed, `2` migration pending). The CLI downloads the `Duende.Storage.CliPlugin` from nuget.org, resolving its version from a restored project referencing `Duende.Storage.*` (otherwise pass `--plugin-version`). Plugin commands, options and resolution order: [Duende CLI reference](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/duende-cli/). Oracle without CLI: `BuildMigrationScript` for a DBA.
- 8.1 changes the stored data format: no rolling upgrade (back up, stop all instances, migrate, start the new version). Pipelines: [database migrations](https://docs.duendesoftware.com/identityserver/deployment/database-migrations/).
- Never hide a missing connection string or continue after a migration failure.

## Multiple Storage Instances

A *data category* (`configuration`, `operational`, `dynamic-schemas`, `user-management`) maps to a *storage instance* (`StorageInstanceId`) via `IStorageInstanceRouter`. Unmapped categories fall back to `StorageInstanceId.Default`.

| Method | Category |
|--------|----------|
| `AddConfigurationStorage(...)` | `configuration` |
| `AddOperationalStorage(...)` | `operational` |
| `AddDynamicSchemas(...)` | `dynamic-schemas` |
| `AddUserManagement(...)` | `user-management` |
| `AddSpaces(...)` | `spaces` |

```csharp
var operationalInstanceId = StorageInstanceId.Create("operational");

builder.Services.AddIdentityServer()
    .AddStorage(storage => storage.AddSqlite(o => o.ConnectionString = configConn))          // default instance
    .AddConfigurationStorage()
    .AddStorage(operationalInstanceId, storage => storage.AddSqlite(o => o.ConnectionString = opsConn))
    .AddOperationalStorage(operationalInstanceId);

// Migrate EVERY instance
var factory = app.Services.GetRequiredService<IStorageInstanceSchemaFactory>();
await (await factory.GetStorageInstanceSchema(StorageInstanceId.Default, ct)).MigrateAsync(ct);
await (await factory.GetStorageInstanceSchema(operationalInstanceId, ct)).MigrateAsync(ct);
```

Rules:
- Each category maps to **one** instance per application; mapping it twice to different instances (even from different products) throws `InvalidOperationException`. Selecting a second provider for the same instance also throws.
- `IStorageInstanceSchema.MigrateAsync` only migrates the default instance; use `IStorageInstanceSchemaFactory.GetStorageInstanceSchema(id, ct)` for named instances. The CLI migrates one connection string at a time, so run it per instance.
- Outbox processing and purge are registered once and discover every instance automatically.
- With Spaces, every category resolves to its mapped instance first, then to the space's pool within that instance.

## Configuration Admin APIs

`AddConfigurationStorage()` registers .NET service APIs (not HTTP endpoints). You expose them behind your own authenticated/authorized/audited admin app, CLI or deployment process.

| Service | Manages |
|---------|---------|
| `IClientAdmin` | Clients incl. secrets (`CreateSecretAsync`/`DeleteSecretAsync`; `GetByClientIdAsync`) |
| `IApiScopeAdmin` | API scopes |
| `IApiResourceAdmin` | API resources, scope relationships, API secrets |
| `IIdentityResourceAdmin` | Identity resources |
| `IIdentityProviderAdmin` | Dynamic identity providers |
| `ISamlServiceProviderAdmin` | SAML service providers |

Create referenced scopes before the resources/clients that use them.

```csharp
using Duende.IdentityServer.Admin;
using Duende.IdentityServer.Admin.Clients;

SaveResult<ClientId> result = await clientAdmin.CreateAsync(new CreateClient
{
    ClientId = "inventory-worker",
    ClientName = "Inventory worker",
    AllowedGrantTypes = ["client_credentials"],
    AllowedScopes = ["inventory.read"],
    ClientSecrets = [ new CreateClientSecret { PlaintextValue = secretFromVault } ]
}, ct);
```

Create models use typed IDs, not `Guid` (`ApiScopeId`, `ClientId`, `SecretId`, ...); full model/property reference: [admin APIs](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/admin-apis/). Key points: `CreateApiScope` (`Name`, `DisplayName`), `CreateApiResource` (`Scopes`), `CreateIdentityResource` (`UserClaims`), `CreateIdentityProvider` (`Scheme`, `Type`; settings are **`ExtendedProperties`**, e.g. `provider.ExtendedProperties.Set(DefaultOidcProviderSchema.Authority, ...)`), `CreateSamlServiceProvider` (`EntityId`, `AssertionConsumerServiceUrls`; certificates are public-key only). Get by name/key: `GetByNameAsync`, `GetBySchemeAsync`, `GetByEntityIdAsync`, `GetByClientIdAsync`. Custom SAML SP validation: `ISamlServiceProviderConfigurationValidator` via `AddSamlServiceProviderConfigurationValidator<T>()` (see admin APIs docs).

- Results: create/update/delete return `SaveResult<TId>` (check `IsSuccess`; `Id`, `Version`, `Errors`); get returns `GetResult<T>` (`Found`, `Item`, `Version`).
- **Optimistic concurrency**: updates take an `Update...` model: `var update = current.Item.ToUpdate(); ...; UpdateAsync(id, update, current.Version, ct)` (version from the preceding get/create). Handle validation, duplicate-name, not-found, version-conflict errors.
- `QueryAsync(QueryRequest.Create<ApiScopeFilter, ApiScopeSortField>(new ApiScopeFilter { Name = "inventory" }), ct)` — filters can be *contains* matches, so compare business identifiers exactly; results are in `page.Results` (list items such as `ClientListItem`, not full config; call `GetAsync` for full). `DeleteAsync(id, ct)`.
- **Secrets**: `UpdateAsync` cannot change secret metadata. Rotate with `CreateSecretAsync(clientId, new CreateClientSecret { PlaintextValue = ... })` then `DeleteSecretAsync(clientId, oldSecretId)` (`IApiResourceAdmin` has the same pair with `CreateApiResourceSecret`). Secret hashing by type: see admin APIs docs. Client secret changes run `IClientConfigurationValidator`; invalid client -> `validation_failed`.

## Querying Admin APIs

Docs: [querying](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/querying/). Every admin `QueryAsync` takes `QueryRequest<TFilter,TSort>`:
- **Typed filter** (`ClientFilter { ClientName = "worker" }`) only covers built-in properties. For extended attributes, `created_at`/`last_updated_at`, or complex logic use a **SCIM-style filter expression** (RFC 7644 3.4.2.2): `FilterBy<ClientFilter> f = SearchExpression.Create("region eq \"emea\" and enabled eq true");` (typed filter and expression are mutually exclusive). Supports SCIM operators (`eq ne co sw ew gt ge lt le pr`, `and or not`; limits on nesting/conditions, see querying docs). Built-in field names win over attribute codes, so schema attribute codes must not collide with them.
- **Sorting**: `SortBy.Ascending/Descending(ClientSortField.ClientName)` or `SortBy.Attribute(code, SortDirection)` (queryable, single-valued only; use object initializer `new QueryRequest<..>{ Sort = ... }`).
- **Paging** (`DataRange`): `FromPage(page,size)` / `FromOffset(skip,take)` give `TotalCount`/`TotalPages` (max size 1000); `ContinuationTokenDataRange.Beginning()` + `DataRange.FromContinuationToken(page.ResultsToken)` cursor-walk without totals: loop until `!HasNextResults`; keep the same filter throughout. Backward paging and `IUserProfileAdmin` sort requirement: querying docs.
- `GetByAttributeAsync(code, value)` looks up by a unique attribute (not-found if attribute isn't `IsUnique`). Duplicate unique value -> `duplicate_value` error.
- Errors: `InvalidQueryException` (check `InvalidQueryReason`; for `IIdentityProviderAdmin` use the `QueryAsync(SchemaId, request, ct)` overload) and `InvalidContinuationTokenException`; full reason lists in the querying docs.
- Runtime `Client.Properties` (in `IProfileService`, validators) is a flat string dictionary of every extension attribute.
- Client and API secrets are **hashed** on write (plaintext in, never returned). **Dynamic identity provider properties (e.g. `ClientSecret`) are stored recoverably — not hashed.** Use encrypted connections, encryption at rest, restricted DB access and protected backups. **Do not grant direct read access to the configuration store as a substitute for an authorized admin API** — go through the admin API (e.g. `IIdentityProviderAdmin`) with proper authorization.
- Register the matching dynamic provider type (`AddOidcDynamicProvider()` / `AddSamlDynamicProvider()`) for IdPs you create.

## Data Extension Schemas

Add typed custom properties (`ExtendedProperties`) to clients, API resources, API scopes, identity resources, dynamic IdPs and SAML SPs without DB schema changes.

**No SQL migrations are needed when adding or changing extension schemas or attributes**: values are stored as generic attribute-value data, so only the schema definition changes. Values that are unknown to the schema or of the wrong type are rejected on write.

| Schema store | Choose when |
|--------------|-------------|
| In-memory: `AddInMemoryDataExtensionSchemas([...])` | Schemas live in code, change via deployment, identical on all nodes (the right choice for most apps: the properties your profile service/validators read ship in the same release) |
| Storage-backed: `AddDynamicSchemas()` (`ISchemaStore` + `ISchemaAdmin`) | Admin system changes schemas at runtime |

```csharp
var department = new TypedAttributeDefinition<string>(AttributeCode.Create("department"), new ScalarAttributeType(ScalarDataType.String));
var schema = new SchemaConfiguration { SchemaId = SchemaId.Client, AttributeDefinitions = [department] };
builder.Services.AddIdentityServer().AddStorage(...).AddInMemoryDataExtensionSchemas([schema]);

var ext = new AttributeValueCollection();
ext.Set(department, "Sales");
await clientAdmin.CreateAsync(new CreateClient { ClientId = "sales", AllowedGrantTypes = ["client_credentials"], ExtendedProperties = ext }, ct);
```

- `SchemaId` has one value per entity type (`SchemaId.Client`, `ApiResource`, `ApiScope`, `IdentityResource`, `SamlServiceProvider`, `OidcIdentityProvider` = `"idp:oidc"`, `SamlIdentityProvider` = `"idp:saml"`, `UserProfile`); custom IdP types via `SchemaId.BuildIdentityProviderId(type)`. One schema per ID. Full schema reference: [schemas](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/schemas/).
- Admin API rejects unknown properties, wrong types, missing required values, duplicates for unique attributes. `IsQueryable` adds indexing cost — only for filter/sort needs. Renaming/removing/retyping/making required is a contract change.
- `AddInMemoryDataExtensionSchemas` does **not** register `ISchemaStore`/`ISchemaAdmin` and has no effect once `AddDynamicSchemas()` is used. With `AddDynamicSchemas()` the DB is the only source: in-memory built-ins are not used and not seeded (create via `ISchemaAdmin.CreateAsync(BuiltInSchemas.SamlProvider, ct)` and check `result.IsSuccess`, otherwise throw using `result.Errors`; e.g. in an `IHostedService` at startup, using `Duende.IdentityServer.Stores.Storage.IdentityProviders` / `Duende.IdentityServer.DataExtensions` (formerly `Duende.Storage.EntityAttributeValue`); `SchemaId.SamlIdentityProvider` = `"idp:saml"`). Update with get → modify → `UpdateAsync(schemaId, schema, version, ct)`. Provision from one deployment process to avoid races.
- **Casing**: string attributes default to `AttributeCasing.Insensitive` (unique checks, filters and `GetByAttributeAsync` ignore case); `new ScalarAttributeType(ScalarDataType.String, AttributeCasing.Sensitive)` for exact. Only strings can be Sensitive.
- **Validation**: saves validate all values incl. nested/list/null (`validation_failed`, nothing stored). After a schema change, reads silently drop values that no longer fit; **saving then permanently removes them**. Date/DateTime formats and null handling: see schemas docs.
- **Built-in schemas** (`BuiltInSchemas.OidcProvider`, `.SamlProvider`, `.UserProfile`): extend with `BuiltInSchemas.OidcProvider.Extend(attr)` or register a full replacement `SchemaConfiguration` with the same `SchemaId` (none of the built-in attributes remain implicitly).
- `AddOidcDynamicProvider()` / `AddSamlDynamicProvider()` register the `idp:oidc` / `idp:saml` schema; creating SAML IdPs with `ExtendedProperties` **requires** `AddSamlDynamicProvider()`.
- SAML SP extensions are **admin-only metadata**: not projected to the runtime `SamlServiceProvider`; don't use them for SAML protocol processing.
- `IUserProfileSchemaAdmin` was removed; use `ISchemaAdmin`.

## Sharing With Duende User Management

Call `AddUserManagement(...)` **without** registering the provider again — it maps `user-management` to the default instance and reuses its DB. Use `AddUserManagement(userManagementInstanceId, configure)` plus `AddStorage(userManagementInstanceId, ...)` for a dedicated DB. With Spaces, User Management data is space-routed by default (profiles, authenticators, roles, groups per space); there is no per-product opt-out. See `identityserver-usermanagement`.

## Migrating From EF Core

No automated/in-place migration; the schemas differ. Rehearse on a production-like copy.
- **Configuration**: back up EF DB; deploy the Duende schema (separate connection string/schema); export via EF contexts and import through admin APIs (scopes and identity resources first); compare counts; stop config writes, final import, switch to `AddStorage` + `AddConfigurationStorage()`. Use admin APIs, never write records directly (validation, relationships, secret handling, concurrency).
- **Secrets**: EF stores one-way hashes; admin APIs take plaintext. Don't import hashes as plaintext: re-provision from a secure source or rotate. Dynamic IdP secrets are recoverable values: transfer only through a protected process.
- **Operational data** (grants, codes, reference/refresh tokens, sessions, PAR, signing keys, SAML state): no supported transfer tool; lowest-risk is a controlled reset in a maintenance window (users/clients re-authenticate; reference/refresh tokens, device flows, sessions stop working). JWT access tokens remain valid if issuer/audience/signing keys stay continuous: plan signing key rollover separately; don't remove old validation keys until tokens signed with them expire. Don't copy rows directly.
- Keep the EF DB read-only after the final export, verify discovery and each flow before reopening traffic, retain backup + rollback window. Don't dual-write.

## Common Pitfalls

1. ❌ Calling only `AddStorage(...)` and expecting data to be stored → ✅ also call `AddConfigurationStorage()`/`AddOperationalStorage()`.
2. ❌ Believing Duende Storage replaces EF Core / treating EF tables as deprecated → ✅ it is an opt-in alternative.
3. ❌ Registering the same provider twice for one instance (or calling `AddStorage` again for User Management) → `InvalidOperationException`.
4. ❌ Migrating only the default instance → ✅ migrate every named instance via `IStorageInstanceSchemaFactory`.
5. ❌ Importing EF secret hashes into admin APIs → ✅ provision plaintext from a vault or rotate.
6. ❌ Exposing admin services without authn/authz/audit → ✅ protect behind an admin policy, anti-forgery for browsers.
7. ❌ Using `AddDynamicSchemas()` and expecting `AddOidcDynamicProvider()`'s in-memory schema to apply → ✅ create the schema via `ISchemaAdmin`.
8. ❌ Giving the production app DDL permissions by default or calling `MigrateAsync` at startup in shared environments → ✅ migrate once in the deployment pipeline (CLI or script).
9. ❌ `Data Source=:memory:` for SQLite tests → ✅ `AddSqliteInMemory()`.
10. ❌ Registering EF stores together with Spaces → fails at startup; use Duende Storage adapters.

## References

- [Duende Storage docs](https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/) (v8.1 reference for admin APIs, querying, schemas, CLI, databases)

## Related Skills

- `identityserver-stores` — EF Core, in-memory, custom stores and caching
- `identityserver-spaces` — multi-tenant isolation built on storage pools
- `identityserver-usermanagement` — shares Duende Storage
- `identityserver-key-management` — signing key store
- `identityserver-deployment` — multi-instance deployment
- `duende-cli` — Duende CLI install, `storage migrate/verify`, exit codes, plugin version resolution
