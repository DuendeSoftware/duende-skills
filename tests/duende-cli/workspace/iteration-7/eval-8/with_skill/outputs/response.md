# GitHub Actions: migrate and verify on SQL Server before deploying

```yaml
jobs:
  migrate-db:
    runs-on: ubuntu-latest
    environment: production
    env:
      DUENDE_STORAGE_CONNECTION_STRING: ${{ secrets.IDS_MIGRATOR_CONNECTION_STRING }} # DDL-capable migrator account
      DUENDE_STORAGE_VERSION: "2.0.0"   # match the Duende.Storage version your app references
    steps:
      - uses: actions/setup-dotnet@v4
        with:
          dotnet-version: '10.0.x'

      - name: Cache NuGet (CLI plugin)
        uses: actions/cache@v4
        with:
          path: ~/.nuget/packages
          key: duende-cli-plugin-${{ env.DUENDE_STORAGE_VERSION }}

      - name: Install Duende CLI
        run: dotnet tool install --global Duende.Cli

      - name: Preview migration SQL
        run: duende storage migrate --provider mssql --plugin-version "$DUENDE_STORAGE_VERSION" --dry-run

      - name: Migrate schema
        run: duende storage migrate --provider mssql --plugin-version "$DUENDE_STORAGE_VERSION"

      - name: Verify schema
        run: |
          set +e
          duende storage verify --provider mssql --plugin-version "$DUENDE_STORAGE_VERSION"
          code=$?
          case $code in
            0) echo "Schema current and valid" ;;
            2) echo "::error::Migration still pending"; exit 2 ;;
            *) echo "::error::Schema drift or verify failure (exit $code)"; exit 1 ;;
          esac

  deploy:
    needs: migrate-db
    runs-on: ubuntu-latest
    steps:
      - run: echo "deploy app here"
```

Notes:
- The connection string comes from a secret via the env var, so it never appears on the command line. Error messages redact it too.
- On an agent with no restored project, `--plugin-version` is required.
- The schema defaults to `dbo`; add `--schema` if you use a different one.
- The migrator account needs DDL rights; the app account gets DML only. Migrate in this separate step, before app instances start, never from app code. Ideally, stop instances and take a backup first.
- If you use several storage instances, run migrate and verify once per connection string.
