# Installing the Duende CLI

The Duende CLI is distributed as a .NET global tool on NuGet, so you need the **.NET SDK** installed (a current LTS/STS SDK such as .NET 8 or later; check `dotnet --version`).

```bash
dotnet tool install --global Duende.Cli
duende --help
```

Make sure `~/.dotnet/tools` is on your `PATH`. Alternatively install it as a local tool in a repo:

```bash
dotnet new tool-manifest
dotnet tool install Duende.Cli
dotnet duende --help
```

Note: I'm not certain of the exact package ID; verify it with `dotnet tool search duende`.
