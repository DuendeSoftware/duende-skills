# IdentityServerOptions + EF data protection

Packages:
```xml
<PackageReference Include="Microsoft.AspNetCore.DataProtection.EntityFrameworkCore" Version="10.0.0" />
<PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" Version="10.0.0" />
```

`DataProtectionKeysContext.cs`:
```csharp
using Microsoft.AspNetCore.DataProtection.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore;

public class DataProtectionKeysContext : DbContext, IDataProtectionKeyContext
{
    public DataProtectionKeysContext(DbContextOptions<DataProtectionKeysContext> options) : base(options) { }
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
    .SetApplicationName("IdentityServer")      // same on all instances
    .PersistKeysToDbContext<DataProtectionKeysContext>();

builder.Services.AddIdentityServer(options =>
    {
        options.IssuerUri = "https://identity.mycompany.com";
        options.LicenseKey = builder.Configuration["IdentityServer:LicenseKey"];
        options.EmitScopesAsSpaceDelimitedStringInJwt = true;
    })
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();

app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!");
app.Run();
```

`appsettings.json` (keep the license key in secrets/env vars in real deployments, e.g. `IdentityServer__LicenseKey`):
```json
{
  "IdentityServer": { "LicenseKey": "" },
  "ConnectionStrings": { "DataProtection": "Server=...;Database=IdentityServer;..." }
}
```

Run `dotnet ef migrations add DataProtection --context DataProtectionKeysContext` and `dotnet ef database update`.

Notes: all instances share the key ring and application name so cookies, state and IdentityServer's automatic signing keys (which are protected with data protection) work across nodes. Consider `ProtectKeysWith...` (certificate/Azure Key Vault) to encrypt keys at rest.
