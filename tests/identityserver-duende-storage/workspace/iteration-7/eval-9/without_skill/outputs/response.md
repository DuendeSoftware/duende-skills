# Applying the schema in CI/CD without giving the app DDL rights

The principle: **separate the migration identity from the runtime identity.**

- **Migration account** (used only by the pipeline): has DDL rights (CREATE, ALTER, DROP on the schema).
- **App account:** has only SELECT, INSERT, UPDATE and DELETE on the tables, and sequence usage.
- Turn off automatic migration at app startup.

## Steps
1. Generate idempotent SQL scripts per provider at build time, using the storage's script generator or migrator CLI (with EF: `dotnet ef migrations script --idempotent`). Store them as pipeline artifacts and review them.
2. In the deploy stage, apply them with the migration credentials from the secret store:
   - PostgreSQL: `psql "$MIGRATOR_CONN" -v ON_ERROR_STOP=1 -f schema.pg.sql`
   - Oracle: `sql -S migrator/$PWD@db @schema.oracle.sql` (SQLcl or SQL*Plus with `WHENEVER SQLERROR EXIT FAILURE`)
3. Grant rights to the app account:
   - PostgreSQL:
     ```sql
     GRANT USAGE ON SCHEMA ids TO ids_app;
     GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA ids TO ids_app;
     GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA ids TO ids_app;
     ALTER DEFAULT PRIVILEGES IN SCHEMA ids GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO ids_app;
     ```
   - Oracle: the schema owner is the migrator. Grant `SELECT, INSERT, UPDATE, DELETE` on each table to `IDS_APP`, and create synonyms or set `CURRENT_SCHEMA` for the app.
4. Deploy the app with the restricted connection string. The app can check the schema version at startup and fail fast if it doesn't match, but it must not migrate.
