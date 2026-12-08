# Why `--schema` fails with SQLite

SQLite has no schemas, so `--schema` can't be used with `--provider sqlite`. The CLI rejects that combination and `migrate` exits with code 1.

Fix: drop the option.
```bash
export DUENDE_STORAGE_CONNECTION_STRING="Data Source=identityserver.db"
duende storage migrate --provider sqlite
```

`--schema` only applies to `postgresql` (default `public`), `mssql` (default `dbo`) and `oracle` (default: the user's current schema).
