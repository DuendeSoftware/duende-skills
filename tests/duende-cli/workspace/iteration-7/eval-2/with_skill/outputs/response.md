# Updating the Duende CLI

Global tool:
```bash
dotnet tool update --global Duende.Cli
duende version
```

Local tool (from a tool manifest):
```bash
dotnet tool update Duende.Cli
dotnet tool run duende version     # or: dotnet duende version
```

`dotnet tool list -g` (or `dotnet tool list` for local tools) also shows the installed version. To see which storage plugin versions the CLI resolves, run `duende plugin list`. The CLI needs the .NET 10 runtime.
