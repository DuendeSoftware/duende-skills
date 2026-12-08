---
name: duende-cli
description: "Duende CLI (`duende` .NET tool): install/update as global or local tool, `duende storage migrate/verify` (--provider, --dry-run, --schema, DUENDE_STORAGE_CONNECTION_STRING), exit codes (verify 0/1/2), plugin version resolution (--plugin-path, --plugin-version, project context), plugin list/cache clear, and CI/CD usage."
invocable: false
---

# Duende CLI

## When to Use This Skill

- Installing or updating the `duende` tool (global or local tool manifest)
- Migrating or verifying the Duende Storage schema (SQL Server, PostgreSQL, Oracle, SQLite)
- Previewing migration SQL (`--dry-run`) for a DBA
- Interpreting `duende storage verify` exit codes in a pipeline
- Troubleshooting "cannot determine plugin version" or plugin download/cache problems
- Running the CLI in CI/CD or on deployment agents without a project checkout

Docs: https://docs.duendesoftware.com/identityserver/data/providers/duende-storage/duende-cli

## Install and Update

```bash
dotnet tool install --global Duende.Cli
dotnet tool update --global Duende.Cli     # update

# Pin per repository instead:
dotnet new tool-manifest
dotnet tool install Duende.Cli
dotnet tool run duende version             # or: dotnet duende version
```

Requires the **.NET 10 runtime** (any patch version).

## Plugin Model

`storage` isn't built into `duende`. It lives in the NuGet package `Duende.Storage.CliPlugin`, downloaded from nuget.org on first use and cached at `<NuGet global packages>/duende.storage.cliplugin/<version>/` (`NUGET_PACKAGES` moves it). First use of a version needs nuget.org network access.

**Version resolution order:**
1. `--plugin-path <dll>` (load directly, bypass NuGet)
2. `--plugin-version <ver>`
3. Project context: current directory has a **restored** project/solution referencing `Duende.Storage` (directly or via `Duende.Storage.MsSql/PostgreSql/Oracle/Sqlite`); version read from `dotnet list package --include-transitive`. Run `dotnet restore` first.

If none resolves: error suggesting `--plugin-version`/`--plugin-path`. **On deployment agents with only the CLI installed, always pass `--plugin-version`** (match the Duende.Storage version your app uses).

## Commands

| Command | Purpose |
|---|---|
| `duende storage migrate` | Create/upgrade schema |
| `duende storage verify` | Check version + structure, no changes |
| `duende plugin list` | Known plugins + resolved versions |
| `duende plugin cache clear` | Force re-download (corrupt download) |
| `duende version` | CLI version |

### storage migrate

| Option | Notes |
|---|---|
| `--provider` (required) | `postgresql`, `mssql`, `oracle`, `sqlite` |
| `--connection-string` | Falls back to `DUENDE_STORAGE_CONNECTION_STRING` (**prefer the env var**: no secrets in history/process list) |
| `--schema` | Default `public` (pg), `dbo` (mssql), user's current schema (oracle). **Error with sqlite.** |
| `--dry-run` | Connects to read current version, prints SQL, changes nothing |

Behavior: reports current/required version; if current, still verifies structure and fails on drift; if DB is newer than the CLI knows, errors; otherwise migrates.

```bash
export DUENDE_STORAGE_CONNECTION_STRING="Host=db;Database=identityserver;Username=migrator;Password=...;SSL Mode=VerifyFull"
duende storage migrate --provider postgresql --dry-run
duende storage migrate --provider postgresql --plugin-version 2.0.0
duende storage verify  --provider postgresql
```

Run once **per connection string** when using multiple storage instances (e.g. IdentityServer + User Management).

### storage verify

Same options minus `--dry-run`. Checks nullability, keys, FK delete rules, ordered index columns. Use an account that can *see* the tables (SQL Server/Oracle catalogs hide objects without rights, reported as missing).

## Exit Codes

| Command | Code | Meaning |
|---|---|---|
| migrate | 0 | Success, already current, or dry-run done |
| migrate | 1 | Any error (unknown provider, no connection string, DB newer than tool, `--schema` + sqlite) |
| verify | 0 | Current and structurally valid |
| verify | 1 | Schema newer than CLI, structural drift, or check failed |
| verify | 2 | Migration pending (takes precedence over 1) |

Errors redact connection-string values.

## CI/CD Guidance

- Migrate as a **separate pipeline step before app instances start**; never from app code in shared environments.
- Use a dedicated migrator account with DDL rights; the app account gets DML only.
- Typical sequence: stop instances → backup → `migrate --dry-run` (review/DBA) → `migrate` → `verify` (fail pipeline on non-zero) → deploy.
- Pipeline branching on `verify`: `2` = run migrate, `1` = stop and investigate the reported drift (don't deploy; if schema changes are needed, run `migrate`) — see the migration pipeline doc linked under Cross-References.
- Cache `~/.nuget/packages` or pre-seed it for air-gapped agents (or use `--plugin-path`).
- No CLI available? Migrate from code (`IStorageInstanceSchema`) incl. script generation for DBAs.

## Cross-References

- Full migration pipeline (stop/backup/migrate/verify/deploy, EF bundles, readiness probes, GitHub Actions/Kubernetes): `identityserver-deployment` → [docs/database-migrations.md](../identityserver-deployment/docs/database-migrations.md)
- FIPS 140-3 / post-quantum readiness: `identityserver-deployment` → [docs/fips-and-post-quantum.md](../identityserver-deployment/docs/fips-and-post-quantum.md)
- Storage provider setup, admin APIs, multiple instances: `identityserver-duende-storage`
