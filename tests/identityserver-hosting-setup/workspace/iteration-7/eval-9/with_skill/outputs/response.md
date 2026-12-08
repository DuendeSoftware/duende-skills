# "The database reports that a Duende Storage table does not exist"

## What it means
In IdentityServer 8.1, Duende Storage throws this `InvalidOperationException` when an operation needs one of its tables and the database doesn't have it. Causes:
- The Storage schema was never created/migrated (most common), or a newer version added tables that weren't migrated.
- The connection string or configured `SchemaName` points to a different database/schema than the one you migrated.

It is raised lazily, when a request first touches the table — **not** at startup — so the app looks healthy until e.g. the first token request.

## Fix
1. Check the connection string and `SchemaName` are what you expect in that environment.
2. Create/upgrade the schema:
   ```bash
   duende storage migrate      # CLI, as a deployment step
   ```
   or in code (e.g. a migration job / startup in dev):
   ```csharp
   using var scope = app.Services.CreateScope();
   var schema = scope.ServiceProvider.GetRequiredService<IStorageInstanceSchema>();
   await schema.MigrateAsync();
   ```

## Prevent
- Run `duende storage migrate` in your CI/CD pipeline before deploying the new app version.
- Run `duende storage verify` as a pre-deployment/readiness check to detect missing tables or schema drift before traffic arrives (fail the deploy if it fails).
- Keep connection strings/`SchemaName` per environment under config management; avoid migrating at startup across many instances in production.
- See https://docs.duendesoftware.com/identityserver/troubleshooting/

## Template for a new host
```bash
dotnet new install Duende.Templates
dotnet new list duende
```
- `duende-is-empty` – minimal host (good base to add Duende Storage yourself)
- `duende-is-inmem` – in-memory stores + test users (demos)
- `duende-is-ef` – Entity Framework stores
- `duende-is-aspid` – ASP.NET Core Identity
- `duende-is` – full IdentityServer, `duende-is-ui` – UI only

For Duende Storage, start from `duende-is-empty` (or `duende-is-aspid` if you need user management) and add Storage. Templates currently target .NET 8 — retarget after creation; the generated code is yours to own. See https://docs.duendesoftware.com/identityserver/overview/templates/
