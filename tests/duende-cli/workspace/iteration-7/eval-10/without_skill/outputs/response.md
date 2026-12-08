# Verify reports current version but exits 1

The version number matches, but verify also checks the schema contents (tables, columns, indexes) against what's expected. Exit 1 means drift: the version table says current, but the actual objects differ (manual changes, partially applied migration, wrong schema/provider targeted).

Steps:
1. Re-run with verbose output to see which objects differ.
2. Make sure `--schema`/connection string point at the right database.
3. Fix the drift (revert manual changes or restore missing objects), then re-run verify.
Don't deploy until verify returns 0.
