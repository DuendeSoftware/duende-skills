# Where the storage plugin comes from

`duende storage` is provided by the NuGet package **`Duende.Storage.CliPlugin`**. The CLI downloads it from nuget.org the first time you use a given version and caches it at:

```
<NuGet global packages>/duende.storage.cliplugin/<version>/
```
By default that's `~/.nuget/packages/...`. Setting `NUGET_PACKAGES` moves it.

How the version is chosen: `--plugin-path` first, then `--plugin-version`, then the `Duende.Storage` reference in a restored project in the current directory.

**To force a re-download** (for example after a corrupt download):
```bash
duende plugin cache clear
duende plugin list          # shows known plugins and resolved versions
duende storage verify --provider postgresql --plugin-version 2.0.0   # downloads again
```
To skip NuGet entirely, use `--plugin-path <path-to-dll>`.
