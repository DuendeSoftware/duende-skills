# Why `--provider sqlite --schema main` fails

SQLite has no concept of database schemas in the SQL Server/PostgreSQL sense (`main` is just the attached-database alias). The CLI rejects the `--schema` option for the SQLite provider. Also you likely didn't supply a connection string.

Fix: drop `--schema`:

```bash
duende storage migrate --provider sqlite --connection-string "Data Source=duende.db"
```

Use `--schema` only with providers that support it (SQL Server, PostgreSQL, Oracle).
