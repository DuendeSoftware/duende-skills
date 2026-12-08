# IdentityServerOptions + EF data protection

Packages:
```bash
dotnet add package Microsoft.AspNetCore.DataProtection.EntityFrameworkCore
dotnet add package Microsoft.EntityFrameworkCore.SqlServer
```

`DataProtectionKeysContext.cs`:
```csharp
using Microsoft.AspNetCore.DataProtection.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore;

public class DataProtectionKeysContext(DbContextOptions<DataProtectionKeysContext> options)
    : DbContext(options), IDataProtectionKeyContext
{
    public DbSet<DataProtectionKey> DataProtectionKeys { get; set; } = null!;
}
```

`Program.cs`:
```csharp
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddDbContext<DataProtectionKeysContext>(o =>
    o.UseSqlServer(builder.Configuration.GetConnectionString("DataProtection")));

builder.Services.AddDataProtection()
    .PersistKeysToDbContext<DataProtectionKeysContext>()   // shared across instances
    // .ProtectKeysWithCertificate(cert)                   // encrypt keys at rest
    .SetApplicationName("MyCompany.IdentityServer");       // same on every instance

builder.Services.AddIdentityServer(options =>
    {
        // Only set when the public issuer differs from the address IdentityServer is reached on
        options.IssuerUri = "https://identity.mycompany.com";

        options.LicenseKey = builder.Configuration["IdentityServer:LicenseKey"];

        // "scope": "openid api1" instead of a JSON array (RFC 9068)
        options.EmitScopesAsSpaceDelimitedStringInJwt = true;
    })
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!");
app.Run();
```

Create the table: `dotnet ef migrations add DataProtection --context DataProtectionKeysContext` and `dotnet ef database update --context DataProtectionKeysContext`.

Notes:
- **IssuerUri**: once set, every client/API must validate against exactly `https://identity.mycompany.com`. If you're not behind an address mismatch (e.g. internal K8s host), prefer inference + forwarded headers.
- **License key**: keep it out of source-controlled `appsettings.json`; use user-secrets, env var `IdentityServer__LicenseKey`, or Key Vault.
- **Space-delimited scopes**: APIs checking `scope` claims must handle the string form.
- Data protection keys (cookies, grants, signing keys at rest) are separate from token signing keys; signing keys must also be shared (use the EF operational store / shared key store, not the local `keys/` folder) for multi-instance.
