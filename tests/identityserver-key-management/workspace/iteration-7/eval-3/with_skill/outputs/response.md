# Multi-instance IdentityServer: EF signing key store (SQL Server) and shared Data Protection

With more than one instance, two things must be shared:

1. **Signing keys.** All instances must see the same keys in the same store. Use the EF operational store, which uses the `Keys` table through `ISigningKeyStore`.
2. **ASP.NET Core Data Protection keys.** Signing keys are encrypted at rest with Data Protection (`DataProtectKeys = true`). If each instance has its own Data Protection key ring, instance B can't decrypt a key written by instance A. You'd see `CryptographicException: The key {ID} was not found in the key ring` or `Error unprotecting key with kid ...`.

## Packages

```xml
<ItemGroup>
  <PackageReference Include="Duende.IdentityServer" Version="8.0.0" />
  <PackageReference Include="Duende.IdentityServer.EntityFramework" Version="8.0.0" />
  <PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" Version="10.0.0" />
  <PackageReference Include="Microsoft.AspNetCore.DataProtection.EntityFrameworkCore" Version="10.0.0" />
  <PackageReference Include="Microsoft.EntityFrameworkCore.Design" Version="10.0.0" />
</ItemGroup>
```

## DataProtectionKeysContext.cs

```csharp
using Microsoft.AspNetCore.DataProtection.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore;

public class DataProtectionKeysContext(DbContextOptions<DataProtectionKeysContext> options)
    : DbContext(options), IDataProtectionKeyContext
{
    public DbSet<DataProtectionKey> DataProtectionKeys => Set<DataProtectionKey>();
}
```

## Program.cs

```csharp
using System.Security.Cryptography.X509Certificates;
using Duende.IdentityServer.Models;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("DefaultConnection")!;
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

// Shared, persistent Data Protection for every instance
builder.Services.AddDbContext<DataProtectionKeysContext>(o =>
    o.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly)));

builder.Services.AddDataProtection()
    .PersistKeysToDbContext<DataProtectionKeysContext>()
    // Encrypt the Data Protection keys at rest. Every instance must use the same certificate
    // (or use ProtectKeysWithAzureKeyVault).
    .ProtectKeysWithCertificate(LoadDataProtectionCertificate(builder.Configuration))
    // Must be the same on every instance and across deployments
    .SetApplicationName("My.IdentityServer");

builder.Services.AddIdentityServer(options =>
{
    // Automatic key management is on by default; keep encrypting keys at rest
    options.KeyManagement.Enabled = true;
    options.KeyManagement.DataProtectKeys = true;
})
    .AddInMemoryClients(new List<Client>
    {
        new Client
        {
            ClientId = "web-app",
            ClientSecrets = { new Secret("secret".Sha256()) },
            AllowedGrantTypes = GrantTypes.Code,
            RedirectUris = { "https://localhost:5002/signin-oidc" },
            AllowedScopes = { "openid", "profile", "api1" }
        },
        new Client
        {
            ClientId = "machine-client",
            ClientSecrets = { new Secret("secret".Sha256()) },
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            AllowedScopes = { "api1" }
        }
    })
    .AddInMemoryApiScopes(new List<ApiScope>
    {
        new ApiScope("api1", "My API")
    })
    .AddInMemoryIdentityResources(new List<IdentityResource>
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    })
    // Signing keys (and persisted grants) go to SQL Server
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly));
        options.EnableTokenCleanup = true;
    });

var app = builder.Build();

app.UseIdentityServer();

app.MapGet("/", () => "IdentityServer is running");

app.Run();

static X509Certificate2 LoadDataProtectionCertificate(IConfiguration config) =>
    X509CertificateLoader.LoadPkcs12(
        File.ReadAllBytes(config["DataProtection:CertificatePath"]!),
        config["DataProtection:CertificatePassword"]);
```

## Migrations

Run these once from a deployment step, not from every instance at startup:

```bash
dotnet ef migrations add InitialPersistedGrant -c PersistedGrantDbContext -o Data/Migrations/PersistedGrantDb
dotnet ef migrations add InitialDataProtection -c DataProtectionKeysContext -o Data/Migrations/DataProtection
dotnet ef database update -c PersistedGrantDbContext
dotnet ef database update -c DataProtectionKeysContext
```

## Multi-instance notes

- **Same application name everywhere.** If `SetApplicationName` is missing or different, keys break after a redeploy or across instances.
- **Back up both together.** A backup of the `Keys` table is useless without the matching Data Protection keys (and the certificate that protects them). Back up and restore them as a pair.
- **First-key race.** At first start several instances may each create a key. `InitializationDuration` (5 minutes) helps by re-checking the store. In 8.1+, real cross-node coordination of key creation needs Duende Storage or Spaces. The EF store on its own only uses a process-local lock, so duplicate keys are possible but harmless: all of them are published.
- **Caching.** Keys are cached for `KeyCacheDuration` (24 hours). `PropagationTime` (14 days) gives every instance and client time to see a new key before it signs.
- **Sticky sessions don't fix this.** Data Protection and signing keys must be shared anyway.
