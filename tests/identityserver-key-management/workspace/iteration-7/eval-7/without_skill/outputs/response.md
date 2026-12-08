# "The key was not found in the key ring" behind a load balancer

## Cause

Two things are stored per instance:
1. **ASP.NET Core Data Protection keys**, which by default are kept in a local per-machine or per-container location.
2. **IdentityServer's automatic signing keys**, which by default are in the local `keys` folder. These are encrypted with Data Protection.

Each node has its own Data Protection key ring. When node B tries to unprotect data or a signing key that node A created, it fails with `CryptographicException: The key ... was not found in the key ring`. The same applies to cookies and state. Nodes also end up creating and announcing different signing keys.

## Fix: share both

```csharp
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.DataProtection.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore;

var cs = builder.Configuration.GetConnectionString("DefaultConnection");

builder.Services.AddDbContext<DataProtectionKeysContext>(o => o.UseSqlServer(cs));
builder.Services.AddDataProtection()
    .PersistKeysToDbContext<DataProtectionKeysContext>()
    .SetApplicationName("IdentityServer");

builder.Services.AddIdentityServer()
    .AddInMemoryClients(/* ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryIdentityResources(/* ... */)
    .AddOperationalStore(o =>
        o.ConfigureDbContext = b => b.UseSqlServer(cs,
            sql => sql.MigrationsAssembly(typeof(Program).Assembly.GetName().Name)));

public class DataProtectionKeysContext(DbContextOptions<DataProtectionKeysContext> o)
    : DbContext(o), IDataProtectionKeyContext
{
    public DbSet<DataProtectionKey> DataProtectionKeys { get; set; } = null!;
}
```

Add `Microsoft.AspNetCore.DataProtection.EntityFrameworkCore`, then run migrations for both contexts.

Afterwards, delete the old per-node `keys` folders. Existing signing keys that were protected by the old key rings can't be decrypted anymore. Users may have to sign in again once.

Alternatives: you can use a shared file share (`PersistKeysToFileSystem`) for both, or Azure Blob/Redis for Data Protection. In Azure, add `ProtectKeysWithAzureKeyVault`.
