# Migrating PostgreSQL without a password on the command line

Avoid passing the connection string with the password as an argument (it ends up in shell history and process lists). Supply it via an environment variable instead:

```bash
export DUENDE_STORAGE_CONNECTION_STRING="Host=db.example.com;Database=duende;Username=duende_migrator;Password=$(cat /run/secrets/pg_password)"
duende storage migrate --provider postgresql
```

Other options:
- Use a PostgreSQL `~/.pgpass` file (permissions 0600) or the `PGPASSWORD` env var; Npgsql honors these, so the connection string can omit `Password=`.
- In CI, inject the secret from your secret store as an env var.

Check `duende storage migrate --help` for the exact option / env var name the CLI reads the connection string from.
