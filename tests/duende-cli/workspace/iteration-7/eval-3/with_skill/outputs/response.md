# Migrating PostgreSQL without a password on the command line

Leave out `--connection-string`. The CLI then reads the `DUENDE_STORAGE_CONNECTION_STRING` environment variable, so the secret never shows up in shell history or the process list. Error messages also redact connection-string values.

```bash
# set it from your secret store or CI secret; don't type it inline in shared shells
export DUENDE_STORAGE_CONNECTION_STRING="Host=db;Database=identityserver;Username=migrator;Password=$DB_PASSWORD;SSL Mode=VerifyFull"

# 1. Preview the SQL; nothing is changed
duende storage migrate --provider postgresql --dry-run

# 2. Apply it (pass --plugin-version if you're not in a restored project that references Duende.Storage)
duende storage migrate --provider postgresql --plugin-version 2.0.0

# 3. Verify; a non-zero exit code means something is wrong
duende storage verify --provider postgresql --plugin-version 2.0.0

unset DUENDE_STORAGE_CONNECTION_STRING
```

Notes:
- The schema defaults to `public`. Use `--schema <name>` to target a different one.
- Use a dedicated migrator account with DDL rights. The app's own account should have DML rights only.
- Run the migration once per connection string if you have several storage instances.
