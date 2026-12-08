# Namespace changes: IdentityServer4 → Duende IdentityServer

The rule: replace the `IdentityServer4` prefix with `Duende.IdentityServer` and **keep the sub-namespace**. `IdentityModel` becomes `Duende.IdentityModel`.

| Old | New |
|---|---|
| `using IdentityServer4;` | `using Duende.IdentityServer;` |
| `using IdentityServer4.Models;` | `using Duende.IdentityServer.Models;` |
| `using IdentityServer4.Services;` | `using Duende.IdentityServer.Services;` |
| `using IdentityServer4.EntityFramework.DbContexts;` | `using Duende.IdentityServer.EntityFramework.DbContexts;` |
| `using IdentityServer4.EntityFramework.Mappers;` | `using Duende.IdentityServer.EntityFramework.Mappers;` |
| `using IdentityModel;` | `using Duende.IdentityModel;` |

The same applies to `.Stores`, `.Validation`, `.Events`, `.Extensions`, `.Test` and `.EntityFramework.Options`.

## Packages first
The namespaces only resolve after you change the packages: `IdentityServer4*` → `Duende.IdentityServer*` (8.1.*), and `IdentityModel` → `Duende.IdentityModel`. Duende IdentityServer v8 also needs `net10.0`.

## Bulk replace (bash/macOS)
```bash
# Order matters: handle IdentityModel carefully so you don't touch Duende.IdentityModel twice
grep -rl --include=*.cs --include=*.cshtml 'IdentityServer4' . | xargs sed -i '' 's/IdentityServer4/Duende.IdentityServer/g'
grep -rlE --include=*.cs --include=*.cshtml '(using|@using) IdentityModel' . | xargs sed -i '' -E 's/(using|@using) IdentityModel/\1 Duende.IdentityModel/g'
```
Also check:
- `_ViewImports.cshtml` and every `.cshtml` file (`@using IdentityServer4...`)
- Fully qualified type names in code, e.g. `IdentityServer4.Models.Client`
- Strings and configuration (`appsettings.json` logging categories such as `"IdentityServer4": "Debug"` → `"Duende.IdentityServer"`)

## Your files after the change
**Program.cs**
```csharp
using Duende.IdentityServer.EntityFramework.DbContexts;
using Duende.IdentityServer.EntityFramework.Mappers;
using Duende.IdentityServer.Models;
```
**Config.cs**
```csharp
using Duende.IdentityServer.Models;
```
The rest of Config.cs compiles as is: `ApiScope`, `ApiResource { Scopes = { "api1" } }`, `Client`, `GrantTypes` and `Secret.Sha256()` have the same names in Duende. In practice you can drop the unused `Mappers`/`Models` usings from Program.cs, and `System.*` usings are covered by implicit usings on .NET 10.
