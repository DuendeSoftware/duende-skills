## Database Migrations In A CI/CD Pipeline

Extends `identityserver-deployment` ("DB schema changes applied before new app version starts"). Docs: https://docs.duendesoftware.com/identityserver/deployment/database-migrations/

### Principles

- **Never migrate at application startup** in a shared environment (scripts aren't safe to run concurrently from several instances).
- Run migrations as a **separate deployment step** with an identity that has schema-change rights; the app's own connection string should not.
- **Back up first** (engine-native tools); keep the backup until the new version is healthy.
- **Check if a rolling upgrade is possible**. Duende IdentityServer 8.1 with Duende Storage: not possible. With EF it depends on the migration (only safe when it doesn't change/remove anything the old version reads/writes) — but 8.1 also isn't rolling-upgradable with EF (old instances don't enforce the new session concurrency check). See `identityserver-upgrade-v7-to-v8` → docs/v8_0-to-v8_1.md.
- Verify before starting the new version; on failure restore the backup and redeploy the previous version.

### Pipeline stages

1. Stop every instance **and background worker** (EF token cleanup, Duende Storage purge service). A maintenance page doesn't stop workers.
2. Back up after all writers have stopped.
3. Migrate and verify the schema.
4. Deploy/start the new version; its readiness check confirms the schema is ready.
5. If migration/verification fails: roll back (restore backup, redeploy previous version).

### Duende Storage (8.1+)

```bash
duende storage migrate --provider postgresql --dry-run   # review SQL
duende storage migrate --provider postgresql
duende storage verify --provider postgresql
```

- `storage migrate`: exit `0` success (including already up to date / dry run), `1` on error.
- `storage verify`: `0` current and structurally valid, `2` migration pending, `1` any other failure (including structural drift).
- Gate the pipeline on non-zero exit codes. With several storage instances, run migrate+verify once per connection string.
- In CI pass `--plugin-version` (the `Duende.Storage` package version your app references) when there's no restored project for the CLI to read it from. Install via `dotnet new tool-manifest` + `dotnet tool install Duende.Cli`.

### Entity Framework

Build one migrations bundle per DbContext (`PersistedGrantDbContext`, `ConfigurationDbContext`) from the app project directory and run each against the production connection string:

```bash
dotnet ef migrations bundle -c PersistedGrantDbContext --self-contained -r linux-x64 --output artifacts/persisted-grant-bundle
dotnet ef migrations bundle -c ConfigurationDbContext --self-contained -r linux-x64 --output artifacts/configuration-bundle
./artifacts/persisted-grant-bundle --connection "$PERSISTED_GRANT_CONNECTION_STRING"
./artifacts/configuration-bundle --connection "$CONFIGURATION_CONNECTION_STRING"
```

- `--self-contained -r <rid>` means the host doesn't need the SDK, EF tools or .NET runtime; without it the runtime is required. Re-running a bundle is a no-op when current.
- Alternative for DBA review: `dotnet ef migrations script --idempotent -c <Context> --output file.sql` (not supported on every provider, e.g. SQLite).
- `dotnet ef migrations has-pending-model-changes` checks the *model*, not the database — a CI check, not a deployment gate. Use `GetPendingMigrationsAsync()` in a readiness check.

### Readiness checks

- EF: `/health/ready` returns 503 if `GetPendingMigrationsAsync()` is non-empty on either context.
- Duende Storage: resolve `IStorageInstanceSchemaFactory`, call `GetStorageInstanceSchema(instanceId, ct)` for each configured instance (`StorageInstanceId.Default`, …), then `schema.CheckVersionAsync(ct)`; return 503 when `!IsCompatible`.

### CI/CD notes

- GitHub Actions: serialize with `concurrency: { group: migrate-production-database, cancel-in-progress: false }` (`workflow_dispatch` and `environment:` do not serialize runs). Order: stop app → backup → migrate/verify → release-specific data migrations → deploy; add `if: failure()` rollback job.
- Release-specific data migrations (e.g. re-indexing User Management 1.0 users with unique attributes when upgrading to 8.1) run after the schema migration and before deploy.
- Kubernetes: run migration as a `Job` with a privileged connection string that completes before the Deployment rolls out; app pods get a readiness probe checking the schema.
- Single host: stop service → backup → migrate → start, checking exit codes at each step.
