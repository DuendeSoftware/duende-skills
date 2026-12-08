# Storage plugin source and re-download

The CLI downloads the provider plugin as a NuGet package (from nuget.org or your configured NuGet feeds/`nuget.config`) and caches it locally (in the user profile, e.g. under `~/.duende` or the NuGet global packages folder).

To force a re-download:
- Clear the cache directory the CLI uses (see `duende --help` / verbose output for its path), or
- `dotnet nuget locals global-packages --clear` if it uses the NuGet cache, or
- Use a `--force`/no-cache option if your version offers one.

For private feeds, configure `nuget.config` so the agent can reach them.
