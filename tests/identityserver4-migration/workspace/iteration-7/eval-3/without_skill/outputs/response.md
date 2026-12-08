# Namespace changes

The general rule: `IdentityServer4` becomes `Duende.IdentityServer`.

| IdentityServer4 | Duende IdentityServer |
|---|---|
| `using IdentityServer4;` | `using Duende.IdentityServer;` |
| `using IdentityServer4.Models;` | `using Duende.IdentityServer.Models;` |
| `using IdentityServer4.Services;` | `using Duende.IdentityServer.Services;` |
| `using IdentityServer4.Stores;` | `using Duende.IdentityServer.Stores;` |
| `using IdentityServer4.Validation;` | `using Duende.IdentityServer.Validation;` |
| `using IdentityServer4.Extensions;` | `using Duende.IdentityServer.Extensions;` |
| `using IdentityServer4.Events;` | `using Duende.IdentityServer.Events;` |
| `using IdentityServer4.Test;` | `using Duende.IdentityServer.Test;` |
| `using IdentityServer4.EntityFramework.DbContexts;` | `using Duende.IdentityServer.EntityFramework.DbContexts;` |
| `using IdentityServer4.EntityFramework.Mappers;` | `using Duende.IdentityServer.EntityFramework.Mappers;` |
| `using IdentityServer4.EntityFramework.Entities;` | `using Duende.IdentityServer.EntityFramework.Entities;` |
| `using IdentityModel;` | `using Duende.IdentityModel;` (IdentityModel 7+ / Duende.IdentityModel package; older Duende versions still use `IdentityModel`) |

Also update fully qualified references, e.g. `IdentityServer4.IdentityServerConstants` → `Duende.IdentityServer.IdentityServerConstants`, and `@using IdentityServer4` in `_ViewImports.cshtml`.

Bulk replace (macOS/Linux):
```bash
grep -rl "IdentityServer4" --include=*.cs --include=*.cshtml . \
  | xargs sed -i '' 's/IdentityServer4/Duende.IdentityServer/g'
```
Review the diff afterwards (don't touch migration snapshot class names blindly; existing migration files referencing `IdentityServer4.EntityFramework...` types are fine to update too).

## Program.cs
```csharp
using Duende.IdentityServer.EntityFramework.DbContexts;
using Duende.IdentityServer.EntityFramework.Mappers;
using Duende.IdentityServer.Models;
```

## Config.cs
```csharp
using Duende.IdentityServer.Models;
using System.Collections.Generic;
```
The types (`IdentityResource`, `ApiScope`, `ApiResource`, `Client`, `GrantTypes`, `Secret`, `Sha256()`) keep the same names, so the rest of Config.cs compiles unchanged.
