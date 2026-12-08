# Reviewing SQL before applying to Oracle

Generate the migration as a script instead of executing it:

```bash
duende storage script --provider oracle --output migrate.sql
# or: duende storage migrate --provider oracle --dry-run > migrate.sql
```

Hand `migrate.sql` to the DBA. After approval either they run it with SQL*Plus/SQLcl, or you run `duende storage migrate`, then `duende storage verify` to confirm the version. Check `--help` for the exact script/dry-run option in your CLI version.
