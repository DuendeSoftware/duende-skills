# GitHub Actions: migrate & verify on SQL Server

```yaml
jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: production
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-dotnet@v4
        with:
          dotnet-version: '9.0.x'
      - name: Install Duende CLI
        run: dotnet tool install --global Duende.Cli
      - name: Migrate schema
        env:
          DUENDE_STORAGE_CONNECTION_STRING: ${{ secrets.SQLSERVER_CONNECTION_STRING }}
        run: duende storage migrate --provider sqlserver --schema dbo
      - name: Verify schema
        env:
          DUENDE_STORAGE_CONNECTION_STRING: ${{ secrets.SQLSERVER_CONNECTION_STRING }}
        run: duende storage verify --provider sqlserver --schema dbo
      - name: Deploy app
        if: success()
        run: ./deploy.sh
```

Keep the connection string in secrets, pin the CLI version for reproducibility, and let a non-zero verify exit code block the deploy.
