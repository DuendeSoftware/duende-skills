# "A Duende Storage table does not exist"

**Meaning:** IdentityServer is configured to use database-backed stores (configuration/operational data — clients, grants, keys, sessions, etc.), but the schema hasn't been created or is out of date for the version you're running. The store queried a table that isn't there. Common causes: migrations never applied, upgraded to 8.1 (which added/changed tables) without applying the new migrations, wrong connection string/database/schema, or the app's DB user can't see the schema.

**Fix:**
1. Confirm the connection string points to the intended database and schema.
2. Generate/apply the schema migrations for your version:
   ```bash
   dotnet ef migrations add Upgrade_8_1 --context ConfigurationDbContext -o Migrations/Configuration
   dotnet ef migrations add Upgrade_8_1 --context PersistedGrantDbContext -o Migrations/PersistedGrant
   dotnet ef database update --context ConfigurationDbContext
   dotnet ef database update --context PersistedGrantDbContext
   ```
   (Use whatever context/migration tooling your Duende storage provider ships with; or run its provided SQL scripts.)
3. Restart and verify.

**Prevent:**
- Apply migrations as part of deployment (CI/CD step, migration bundle `dotnet ef migrations bundle`, or a startup/seed step for dev only):
  ```csharp
  using var scope = app.Services.CreateScope();
  scope.ServiceProvider.GetRequiredService<PersistedGrantDbContext>().Database.Migrate();
  scope.ServiceProvider.GetRequiredService<ConfigurationDbContext>().Database.Migrate();
  ```
- Read the release/upgrade notes on every IdentityServer upgrade and generate new migrations.
- Add a health check that verifies DB connectivity/schema; test upgrades in staging.
- Avoid auto-migrating in multi-instance production at startup (races); run once per deployment.

**Template for a new host:** install `dotnet new install Duende.Templates`, then:
- `duende-is-ef` — IdentityServer with Entity Framework–backed stores (best fit when you want database storage),
- `duende-is-aspid` — with ASP.NET Identity users,
- `duende-is-inmem` — in-memory, for demos/dev,
- `duende-is-empty` — bare minimum.

Example: `dotnet new duende-is-ef -n MyIdentityServer`.
