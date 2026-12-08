# Migrating production from EF Core stores to Duende Storage

**Key facts:** there is no automated or in-place migration because the schemas differ. Duende Storage requires IdentityServer 8.1. Staying on EF Core is fully supported, so make sure you need Duende Storage first (admin APIs, extension schemas, Spaces, User Management). **Rehearse the whole plan on a production-like copy.**

## Phase 0: Preparation
1. Upgrade to IdentityServer 8.1 on the EF stores first and ship that on its own.
2. Choose the database (SQL Server, PostgreSQL or Oracle; never SQLite in production). Create a **new** database or schema with its own connection string. Use a DDL-capable identity for migration only, and a DML-only identity for the app.
3. Deploy the schema in the pipeline:
   ```bash
   DUENDE_STORAGE_CONNECTION_STRING="$DDL_CONN" duende storage migrate --provider mssql
   DUENDE_STORAGE_CONNECTION_STRING="$APP_CONN" duende storage verify  --provider mssql   # exit 0 required
   ```
4. Recreate any custom properties (EF `Properties`) as data extension schemas, so the import can validate them.

## Phase 1: Configuration data
1. **Back up the EF database.**
2. Write an import tool that reads through the EF `ConfigurationDbContext` and writes **only through the admin APIs** (`IApiScopeAdmin`, `IIdentityResourceAdmin`, `IApiResourceAdmin`, `IClientAdmin`, `IIdentityProviderAdmin`, `ISamlServiceProviderAdmin`). Never insert rows directly: you would bypass validation, relationships, secret hashing and concurrency.
3. Order: **API scopes and identity resources → API resources → clients → identity providers/SAML SPs.** Check every `SaveResult`, and log and fail on errors.
4. Dry-run it, compare counts and spot-check entities. Repeat until clean.

## Phase 2: Secrets
- EF stores **one-way hashes**, but the admin APIs expect **plaintext** and hash it themselves. **Never import a hash as if it were plaintext.** That would silently break every client.
- Options per client: re-provision the plaintext from your vault (`CreateClientSecret { PlaintextValue = … }`), or **rotate**. Issue a new secret, deliver it to the client owner, then remove the old one later (`CreateSecretAsync` / `DeleteSecretAsync`). Coordinate rotation with client owners before cutover.
- Same for API resource secrets (`CreateApiResourceSecret`).
- Dynamic IdP secrets are recoverable values. Move them only through a protected process: no spreadsheets or logs.

## Phase 3: Operational data (tokens, sessions)
There is **no supported transfer tool**, and copying rows is not supported. Plan a **controlled reset**:
- **Lost:** refresh tokens, reference tokens, authorization codes, device-flow requests, PAR requests, consent grants, server-side sessions, SAML state. Users sign in again; clients repeat refresh-token or device flows; users may see consent again.
- **Signing keys:** keep them continuous. If you use automatic key management, carry the keys over (or use static keys from Key Vault) and plan a rollover. **Don't remove old validation keys** until every JWT signed with them has expired. With the same issuer, audience and keys, **JWT access tokens stay valid** for their lifetime.
- Tell client owners and users ahead of time, and pick a low-traffic window.

## Phase 4: Cutover (maintenance window)
1. Freeze configuration writes (admin UI read-only).
2. Run the final config import and compare counts again.
3. Deploy the app with:
   ```csharp
   .AddStorage(s => s.AddMsSql(...))
   .AddConfigurationStorage()
   .AddOperationalStorage()
   .AddServerSideSessions()
   ```
   (remove `AddConfigurationStore`/`AddOperationalStore`). Don't call `MigrateAsync` at startup in production.
4. Verify discovery, JWKS, and each flow (code+PKCE, client credentials, refresh, logout, external IdPs) before reopening traffic.
5. **Keep the EF database read-only** as your rollback path for the agreed window. **No dual writes.** If you roll back, configuration changes made after cutover must be replayed by hand.

## Phase 5: After cutover
- Move admin tooling to the admin APIs, behind authorization and audit.
- Review `StoragePurgeOptions` (the purge job runs hourly by default) and remove the EF token cleanup jobs.
- After the retention window, archive and decommission the EF database. Protect its backups, which contain IdP secrets.
