# Applying the Duende Storage schema in CI/CD (PostgreSQL & Oracle) without DDL rights for the app

**Approach:** split identities. A **migration identity** with DDL rights runs in one pipeline step. The **app identity** gets only DML (select/insert/update/delete) on the Duende Storage objects. Never call `MigrateAsync` at app startup in shared environments: concurrent migrations during scale-out or rolling deploys are unsafe.

## 1. Install the Duende CLI on the agent
```bash
dotnet tool install --global Duende.Cli   # needs the .NET 10 runtime
```
The CLI downloads the `Duende.Storage.CliPlugin` matching your `Duende.Storage.*` package version from the restored project. If you run it outside the repo, pin it with `--plugin-version`.

## 2. PostgreSQL step
```yaml
- name: Migrate Duende Storage (PostgreSQL)
  env:
    DUENDE_STORAGE_CONNECTION_STRING: ${{ secrets.PG_MIGRATOR_CONN }}   # prefer env var over --connection-string
  run: |
    duende storage migrate --provider postgresql --schema identityserver --dry-run   # review / artifact
    duende storage migrate --provider postgresql --schema identityserver
- name: Verify
  env:
    DUENDE_STORAGE_CONNECTION_STRING: ${{ secrets.PG_APP_CONN }}
  run: duende storage verify --provider postgresql --schema identityserver
```

## 3. Oracle step
The CLI now supports Oracle:
```bash
DUENDE_STORAGE_CONNECTION_STRING="$ORA_MIGRATOR_CONN" \
  duende storage migrate --provider oracle --schema IDENTITYSERVER
DUENDE_STORAGE_CONNECTION_STRING="$ORA_APP_CONN" \
  duende storage verify  --provider oracle --schema IDENTITYSERVER
```
If your DBAs must run scripts themselves, generate one with no DB connection and hand it over:
```csharp
var script = schema.BuildMigrationScript(DatabaseSchemaVersion.Zero); // full script; or from the current version
File.WriteAllText("duende-storage-oracle.sql", script);
```

## 4. `verify` as a gate
Exit codes: `0` = OK, `1` = invalid, newer or failed, `2` = migration pending. Fail the deploy unless it returns 0.

## 5. App configuration (DML-only)
- PostgreSQL: register an `NpgsqlDataSource` with the app user's credentials (from a secret store) and set the same schema name.
- Oracle: `CreateOracleConnection` returns a **new, unopened** connection. Call `AddOracle(_ => { })`, and set `SchemaName = "IDENTITYSERVER"` because the app connects as a **non-owner** user. Grant that user DML on the schema's tables (and synonyms if you use them).
- Readiness: have the app check `IStorageInstanceSchema.CheckVersionAsync()` and report not-ready until `IsCompatible` (`0` means never migrated). Don't hide a failed migration or a missing connection string.

## 6. Other rules
- For multiple storage instances (e.g. a separate operational DB), run migrate and verify **per connection string**.
- 8.1 changes the stored format, so rolling upgrades aren't possible: back up → stop all instances → migrate → start the new version.
