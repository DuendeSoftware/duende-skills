# "Can't determine a plugin version" on a deployment agent

The `storage` command is a plugin (`Duende.Storage.CliPlugin`). The CLI picks the plugin version in this order:
1. `--plugin-path <dll>`
2. `--plugin-version <ver>`
3. Project context: a **restored** project or solution in the current directory that references `Duende.Storage`

Your agent has no project, so none of these resolve. Pass the version explicitly, matching the `Duende.Storage` version your app uses:

```bash
duende storage migrate --provider mssql --plugin-version 2.0.0
duende storage verify  --provider mssql --plugin-version 2.0.0
```

Other options:
- Air-gapped agent: use `--plugin-path /path/to/Duende.Storage.CliPlugin.dll`, or pre-seed or cache the NuGet global packages folder (`~/.nuget/packages`, or wherever `NUGET_PACKAGES` points).
- If you do have the project checked out, run `dotnet restore` first so the CLI can read the version from it.

The first use of a plugin version needs network access to nuget.org.
