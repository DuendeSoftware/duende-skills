# Package and target framework changes

Duende IdentityServer v7 targets **.NET 8** (v7.1+ also supports .NET 9). Use `net8.0` (LTS).

## Package changes
| Remove | Add |
|---|---|
| `IdentityServer4.EntityFramework` 4.1.2 | `Duende.IdentityServer.EntityFramework` 7.x |
| `Microsoft.EntityFrameworkCore.Design` 3.1.15 | `Microsoft.EntityFrameworkCore.Design` 8.0.x |
| `Microsoft.EntityFrameworkCore.SqlServer` 3.1.15 | `Microsoft.EntityFrameworkCore.SqlServer` 8.0.x |

`Duende.IdentityServer.EntityFramework` brings in `Duende.IdentityServer` transitively. If you also use ASP.NET Identity, swap `IdentityServer4.AspNetIdentity` for `Duende.IdentityServer.AspNetIdentity`.

```xml
<Project Sdk="Microsoft.NET.Sdk.Web">
  <PropertyGroup>
    <TargetFramework>net8.0</TargetFramework>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Duende.IdentityServer.EntityFramework" Version="7.*" />
    <PackageReference Include="Microsoft.EntityFrameworkCore.Design" Version="8.0.*">
      <PrivateAssets>all</PrivateAssets>
      <IncludeAssets>runtime; build; native; contentfiles; analyzers; buildtransitive</IncludeAssets>
    </PackageReference>
    <PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" Version="8.0.*" />
  </ItemGroup>
</Project>
```
(Pin exact versions in production.)

## Follow-up
- Replace `using IdentityServer4...` with `using Duende.IdentityServer...` (e.g. `Duende.IdentityServer.EntityFramework.DbContexts`).
- `IdentityModel` package is renamed `Duende.IdentityModel` in newer versions.
- Add EF migrations for both `ConfigurationDbContext` and `PersistedGrantDbContext` (new tables/columns such as `Keys`, `ServerSideSessions`, `PushedAuthorizationRequests`, `IdentityProviders`, and new client columns), review them, then apply.
- Consider moving from Startup to minimal hosting (optional).
- Configure a license key for production.
- Replace `AddDeveloperSigningCredential` with automatic key management (built in) or your own key, and keep the old key available for validation during rollover.
- Update the Quickstart UI to the Duende templates.
