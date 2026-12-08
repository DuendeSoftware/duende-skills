# `duende storage verify` exit codes

| Code | Meaning | Pipeline action |
|---|---|---|
| 0 | Schema is at the current version and structurally valid | Continue the deployment |
| 1 | Schema is newer than this CLI knows, structural drift was found (nullability, keys, FK delete rules, index columns), or the check itself failed (connection, permissions) | Stop. Don't deploy. Read the reported problem and fix it; if schema changes are needed, run `migrate` |
| 2 | A migration is pending. This takes precedence over 1 | Run `duende storage migrate`, then verify again |

```bash
set +e
duende storage verify --provider mssql --plugin-version 2.0.0
code=$?
set -e
case $code in
  0) echo "Schema OK" ;;
  2) echo "Migration pending"; duende storage migrate --provider mssql --plugin-version 2.0.0
     duende storage verify --provider mssql --plugin-version 2.0.0 ;;
  *) echo "Schema drift or verify error; stopping"; exit 1 ;;
esac
```

Tip: run verify with an account that can see the tables. On SQL Server and Oracle, objects the account has no rights to are hidden from the catalog and get reported as missing.
