# Package and target framework changes: IdentityServer4 4.1.2 → Duende IdentityServer v7

You're already on IdentityServer4 v4.x, so you can skip the v3 → v4 stage and go straight to Duende.

## Target framework
Duende IdentityServer **v7.x targets .NET 8** (`net8.0`) and EF Core 8. (The current major, v8.x, needs `net10.0` and EF Core 10. If you can, target v8 directly. The steps are the same; only the version numbers change.)

Moving from `netcoreapp3.1` to .NET 8 skips several framework versions. Follow Microsoft's ASP.NET Core migration guides for each version (3.1→5→6→7→8). Among other things, this brings minimal hosting, nullable reference types and implicit usings.

## Updated csproj (v7)
```xml
<Project Sdk="Microsoft.NET.Sdk.Web">

  <PropertyGroup>
    <TargetFramework>net8.0</TargetFramework>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
  </PropertyGroup>

  <ItemGroup>
    <!-- replaces IdentityServer4.EntityFramework 4.1.2 (it brings in Duende.IdentityServer transitively) -->
    <PackageReference Include="Duende.IdentityServer.EntityFramework" Version="7.*" />
    <PackageReference Include="Microsoft.EntityFrameworkCore.Design" Version="8.0.*">
      <PrivateAssets>all</PrivateAssets>
      <IncludeAssets>runtime; build; native; contentfiles; analyzers; buildtransitive</IncludeAssets>
    </PackageReference>
    <PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" Version="8.0.*" />
  </ItemGroup>

</Project>
```

The equivalent for v8: `net10.0`, `Duende.IdentityServer.EntityFramework` `8.1.*`, and EF Core `10.0.*`.

## Package mapping
| Old | New |
|---|---|
| `IdentityServer4` | `Duende.IdentityServer` |
| `IdentityServer4.EntityFramework` | `Duende.IdentityServer.EntityFramework` |
| `IdentityServer4.AspNetIdentity` | `Duende.IdentityServer.AspNetIdentity` |
| `IdentityModel` | `Duende.IdentityModel` (namespace `Duende.IdentityModel`) |
| `Microsoft.EntityFrameworkCore.*` 3.1.x | Version that matches the framework (8.0.x for v7, 10.0.x for v8) |

## What to do next
- Change the namespaces from `IdentityServer4.*` to `Duende.IdentityServer.*`.
- Create EF migrations for `PersistedGrantDbContext` and `ConfigurationDbContext`. They add new tables such as Keys, ServerSideSessions, IdentityProviders and PushedAuthorizationRequests.
- Set a license key with `options.LicenseKey`, read from a secret store.
- Remove `AddDeveloperSigningCredential` and use automatic key management, or migrate your existing key.
- Keep the issuer URI unchanged, and set `SetApplicationName` and persistent storage for Data Protection.
- Before you start, consider running the Migration Analysis Tool (`MigrationAnalysisController.cs`) against your running IS4 instance.
