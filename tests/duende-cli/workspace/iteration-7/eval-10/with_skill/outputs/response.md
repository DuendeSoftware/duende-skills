# Verify says "current version" but exits 1

Exit code 1 from `duende storage verify` doesn't mean a migration is pending; that's exit code 2. The version number matches, but the **structural check failed**: the CLI found **schema drift**. Verify compares column nullability, primary/unique keys, foreign-key delete rules and ordered index columns, and something differs from what the version expects. Exit 1 can also mean the database schema is newer than the CLI knows, or that the check itself failed.

Common causes:
- Someone changed a table, index or constraint by hand.
- **Permissions**: on SQL Server and Oracle, the catalog hides objects the account can't see, so they're reported as *missing*. Run verify with an account that can see the tables.
- You pointed at the wrong `--schema`.

What to do:
1. Read the drift details in the verify output.
2. Don't deploy (in a pipeline, fail on any non-zero exit).
3. Fix the drift: restore the expected objects, or run `duende storage migrate` if schema changes are needed. Then run verify again until it exits 0.
