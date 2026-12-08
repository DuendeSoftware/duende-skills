# Letting the DBA review the SQL for Oracle

Use `--dry-run`. The CLI connects to read the current schema version, prints the SQL it *would* run, and changes nothing. It exits with 0.

```bash
export DUENDE_STORAGE_CONNECTION_STRING="User Id=migrator;Password=...;Data Source=dbhost:1521/ORCLPDB1"
duende storage migrate --provider oracle --plugin-version 2.0.0 --dry-run > migration-review.sql
```

- `--schema` defaults to the connecting user's current schema. Pass `--schema IDS_OWNER` (for example) to target another one.
- The dry run needs a connection, so the script matches what will actually be applied to that database version.
- After approval, run the same command without `--dry-run`, then `duende storage verify --provider oracle --plugin-version 2.0.0`. Use an account that can see the tables; Oracle hides objects without privileges and verify reports them as missing.
- If you can't use the CLI, you can also generate scripts from code with `IStorageInstanceSchema`.
