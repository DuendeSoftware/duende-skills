# Installing the Duende CLI

The CLI ships as the .NET tool `Duende.Cli`; the command is `duende`.

**Runtime:** it needs the **.NET 10 runtime** (any patch version).

Global install:
```bash
dotnet tool install --global Duende.Cli
duende version
```

Or pin it per repository with a local tool manifest:
```bash
dotnet new tool-manifest
dotnet tool install Duende.Cli
dotnet tool run duende version   # or: dotnet duende version
```

Note: the `storage` commands come from a plugin (`Duende.Storage.CliPlugin`) that is downloaded from nuget.org the first time you use it. That first use needs network access to nuget.org, and the plugin is cached in your NuGet global packages folder.
