# GitHub Actions: migrate DB, then deploy IdentityServer

Structure it as separate jobs: **build → migrate → deploy**, where deploy `needs: migrate` and only runs if the migration job succeeded. Use EF Core migration bundles (or the Duende-provided migration tooling) so the migration is an artifact built from the same commit.

```yaml
name: deploy-identityserver
on:
  push:
    branches: [main]

permissions:
  contents: read
  id-token: write

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-dotnet@v4
        with: { dotnet-version: '10.0.x' }
      - run: dotnet tool restore
      - run: dotnet test --configuration Release
      - run: dotnet publish src/IdentityServer -c Release -o out/app
      - name: Build migration bundle
        run: |
          dotnet ef migrations bundle --project src/IdentityServer \
            --context PersistedGrantDbContext -o out/migrate-operational --self-contained -r linux-x64
          dotnet ef migrations bundle --project src/IdentityServer \
            --context ConfigurationDbContext -o out/migrate-configuration --self-contained -r linux-x64
      - name: Check for pending model changes
        run: dotnet ef migrations has-pending-model-changes --project src/IdentityServer
      - uses: actions/upload-artifact@v4
        with: { name: drop, path: out }

  migrate:
    needs: build
    runs-on: ubuntu-latest
    environment: production        # required reviewers / protection rules gate this
    steps:
      - uses: actions/download-artifact@v4
        with: { name: drop, path: out }
      - name: Backup / snapshot DB
        run: ./scripts/backup-db.sh   # or point-in-time restore marker
      - name: Apply migrations
        env:
          CS: ${{ secrets.IDENTITY_DB_CONNECTION }}
        run: |
          chmod +x out/migrate-*
          out/migrate-configuration --connection "$CS"
          out/migrate-operational --connection "$CS"

  deploy:
    needs: migrate                  # only after migrations succeeded
    if: ${{ success() }}
    runs-on: ubuntu-latest
    environment: production
    concurrency: { group: identityserver-prod, cancel-in-progress: false }
    steps:
      - uses: actions/download-artifact@v4
        with: { name: drop, path: out }
      - name: Deploy
        run: ./scripts/deploy.sh out/app
      - name: Smoke test
        run: |
          curl -fsS https://login.example.com/.well-known/openid-configuration
          curl -fsS https://login.example.com/health/ready
```

## What gates the deploy
- `needs: migrate` – deploy never runs if migration fails.
- GitHub **environment protection** (`production`) – required reviewers, branch restrictions, wait timers.
- `concurrency` – prevents two deployments/migrations running in parallel.
- Pre-checks: tests and `has-pending-model-changes` in build.
- Post-deploy smoke test against discovery/health; roll back the app on failure.

## Guidance
- Make migrations **backward compatible** (expand/contract): old app version must still run against the new schema during rollout; drop columns in a later release.
- Don't run `Database.Migrate()` on app startup with multiple replicas.
- When upgrading Duende IdentityServer major versions, review the release notes for schema changes and generate migrations for them.
- Keep the connection string in secrets / use OIDC federation to the cloud; the migration identity needs DDL rights, the app identity shouldn't.
