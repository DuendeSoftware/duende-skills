# Multi-instance: EF operational store for signing keys and Data Protection in SQL

Add packages: `Microsoft.AspNetCore.DataProtection.EntityFrameworkCore`.

```csharp
using Duende.IdentityServer.EntityFramework.DbContexts;
using Duende.IdentityServer.Models;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.DataProtection.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);
var cs = builder.Configuration.GetConnectionString("DefaultConnection");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

// Data protection: shared key ring + fixed application name
builder.Services.AddDbContext<DataProtectionKeysContext>(o => o.UseSqlServer(cs));
builder.Services.AddDataProtection()
    .PersistKeysToDbContext<DataProtectionKeysContext>()
    .SetApplicationName("IdentityServer");
    // optionally: .ProtectKeysWithCertificate(cert)

builder.Services.AddIdentityServer()
    .AddInMemoryClients(/* ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryIdentityResources(/* ... */)
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly));
        options.EnableTokenCleanup = true;
    });
// AddOperationalStore registers the EF ISigningKeyStore (Keys table), so every instance shares the signing keys.

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();

public class DataProtectionKeysContext(DbContextOptions<DataProtectionKeysContext> options)
    : DbContext(options), IDataProtectionKeyContext
{
    public DbSet<DataProtectionKey> DataProtectionKeys { get; set; } = null!;
}
```

Migrations:
```
dotnet ef migrations add InitialPersistedGrant -c PersistedGrantDbContext -o Data/Migrations/PersistedGrantDb
dotnet ef migrations add DataProtection -c DataProtectionKeysContext
dotnet ef database update -c PersistedGrantDbContext
dotnet ef database update -c DataProtectionKeysContext
```

Why both are needed: the signing keys in the database are encrypted with Data Protection. If instances don't share the same Data Protection key ring and application name, one instance can't decrypt keys created by another. That fails with "key not found in key ring", and each instance creates its own signing key.
