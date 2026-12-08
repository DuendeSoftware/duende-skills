# Migrating Duende Storage in GitHub Actions before deploying IdentityServer

## Principles
- **Never migrate at application startup.** Migration scripts aren't safe to run from several instances at once.
- Run the migration as a **separate pipeline step**, using a connection string with schema-change rights. The app's own connection string shouldn't have those rights.
- **Releases that change stored data can't be rolled out as a rolling upgrade.** 8.1 with Duende Storage is one of them. Stop everything, migrate, then start the new version. Downgrades aren't supported, so back up first.

## Stages
1. Stop all app instances **and background workers**, including the Duende Storage purge service. A maintenance page doesn't stop workers.
2. Back up the database once all writers have stopped.
3. `duende storage migrate`, then `duende storage verify`.
4. Run any release-specific data migrations.
5. Deploy and start the new version. Its readiness check confirms the schema.
6. If any step fails: restore the backup and redeploy the previous version.

## What gates the deploy
Exit codes:
- `duende storage migrate`: `0` = success (including already up to date or a dry run), `1` = error.
- `duende storage verify`: `0` = schema is current and structurally valid, `2` = migration pending, `1` = any other failure (including structural drift).

The deploy job `needs:` the migrate job, so any non-zero exit code stops it. The app's readiness probe is a second gate.

## Workflow
```yaml
name: deploy-identityserver
on:
  workflow_dispatch:
  push:
    branches: [main]

# workflow_dispatch / environment do NOT serialize runs on their own
concurrency:
  group: migrate-production-database
  cancel-in-progress: false

jobs:
  stop-app:
    runs-on: ubuntu-latest
    environment: production
    steps:
      - run: ./scripts/stop-identityserver.sh   # scale to 0, including purge/background workers

  backup:
    needs: stop-app
    runs-on: ubuntu-latest
    environment: production
    steps:
      - run: pg_dump "$DB_ADMIN_CONNECTION" -Fc -f backup-${{ github.run_id }}.dump
        env:
          DB_ADMIN_CONNECTION: ${{ secrets.DB_ADMIN_CONNECTION }}
      - uses: actions/upload-artifact@v4
        with: { name: db-backup, path: backup-*.dump }

  migrate:
    needs: backup
    runs-on: ubuntu-latest
    environment: production
    env:
      ConnectionStrings__Storage: ${{ secrets.DB_MIGRATION_CONNECTION }}  # schema-change rights
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-dotnet@v4
        with: { dotnet-version: '10.0.x' }
      - run: dotnet tool restore   # manifest created with: dotnet new tool-manifest && dotnet tool install Duende.Cli
      - name: Dry run (logs the SQL)
        run: dotnet duende storage migrate --provider postgresql --plugin-version 8.1.0 --dry-run
      - name: Migrate
        run: dotnet duende storage migrate --provider postgresql --plugin-version 8.1.0
      - name: Verify (exit 2 = pending, 1 = failure)
        run: dotnet duende storage verify --provider postgresql --plugin-version 8.1.0
      # Run migrate + verify once per storage instance / connection string if you have several
      - name: Release-specific data migrations
        run: ./scripts/data-migrations.sh

  deploy:
    needs: migrate          # gated: runs only if migrate + verify exited 0
    runs-on: ubuntu-latest
    environment: production
    steps:
      - run: ./scripts/deploy-identityserver.sh   # start the new version; wait for /health/ready

  rollback:
    needs: [migrate, deploy]
    if: failure()
    runs-on: ubuntu-latest
    environment: production
    steps:
      - uses: actions/download-artifact@v4
        with: { name: db-backup }
      - run: pg_restore --clean -d "$DB_ADMIN_CONNECTION" backup-*.dump
        env: { DB_ADMIN_CONNECTION: '${{ secrets.DB_ADMIN_CONNECTION }}' }
      - run: ./scripts/deploy-previous-version.sh
```

`--plugin-version` must match the `Duende.Storage` package version your app references. Pass it in CI, because there's no restored project for the CLI to read it from.

## Readiness check in the app (second gate)
```csharp
public class StorageSchemaHealthCheck(IStorageInstanceSchemaFactory factory) : IHealthCheck
{
    public async Task<HealthCheckResult> CheckHealthAsync(HealthCheckContext context, CancellationToken ct = default)
    {
        var schema = await factory.GetStorageInstanceSchema(StorageInstanceId.Default, ct);
        var result = await schema.CheckVersionAsync(ct);
        return result.IsCompatible
            ? HealthCheckResult.Healthy()
            : HealthCheckResult.Unhealthy("Storage schema not compatible / migration pending");
    }
}

builder.Services.AddHealthChecks().AddCheck<StorageSchemaHealthCheck>("storage-schema", tags: ["ready"]);
app.MapHealthChecks("/health/live", new() { Predicate = _ => false });
app.MapHealthChecks("/health/ready", new() { Predicate = c => c.Tags.Contains("ready") });
```
Readiness returns 503 until the schema is compatible, so the load balancer or Kubernetes never routes traffic to a pod running against an old schema.

On Kubernetes, the equivalent is a migration `Job` with the privileged connection string. It must complete before the Deployment rolls out, and the pods use the readiness probe above.
