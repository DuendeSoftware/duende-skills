# Updating the Duende CLI

```bash
dotnet tool update --global Duende.Cli   # updates to latest stable
dotnet tool list --global                # shows installed version
duende --version                         # if supported by the CLI
```

For a specific version: `dotnet tool update -g Duende.Cli --version x.y.z`. For a local tool, drop `--global` and run in the repo with the tool manifest.
