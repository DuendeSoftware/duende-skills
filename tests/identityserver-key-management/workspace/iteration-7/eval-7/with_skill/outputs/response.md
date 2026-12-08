# Fixing "CryptographicException: The key {ID} was not found in the key ring" behind a load balancer

## What's wrong

Two kinds of keys are involved:

1. **IdentityServer signing keys.** With automatic key management these are written by default to `{ContentRootPath}/keys` on **each instance's local disk**.
2. **ASP.NET Core Data Protection keys.** These encrypt those signing keys at rest (`DataProtectKeys = true`). They also protect cookies, state and so on. By default they live in a **per-machine or per-container** key ring.

Behind a load balancer, each instance has its own key ring (and its own `keys` folder). Data protected by instance A (a signing key file, an auth cookie, OIDC state) reaches instance B, which doesn't have the Data Protection key with that ID. The result is `The key {ID} was not found in the key ring`, or `Error unprotecting key with kid ...`. Containers make this worse: the keys are lost on every redeploy. A missing or changed application name breaks things after redeploys too.

## The fix

- Store **signing keys** in a shared store (the EF operational store on SQL Server). Don't use the per-instance default folder.
- Store **Data Protection keys** in shared, durable storage, encrypt them at rest, and set a fixed **application name**.

### IdentityServer.csproj (add)

```xml
<PackageReference Include="Microsoft.AspNetCore.DataProtection.EntityFrameworkCore" Version="10.0.0" />
<PackageReference Include="Microsoft.EntityFrameworkCore.Design" Version="10.0.0" />
```

### DataProtectionKeysContext.cs

```csharp
using Microsoft.AspNetCore.DataProtection.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore;

public class DataProtectionKeysContext(DbContextOptions<DataProtectionKeysContext> options)
    : DbContext(options), IDataProtectionKeyContext
{
    public DbSet<DataProtectionKey> DataProtectionKeys => Set<DataProtectionKey>();
}
```

### Program.cs

```csharp
using System.Security.Cryptography.X509Certificates;
using Duende.IdentityServer.Models;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("DefaultConnection")!;
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

// 1. Shared Data Protection key ring for all instances
builder.Services.AddDbContext<DataProtectionKeysContext>(o =>
    o.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly)));

builder.Services.AddDataProtection()
    .PersistKeysToDbContext<DataProtectionKeysContext>()
    .ProtectKeysWithCertificate(X509CertificateLoader.LoadPkcs12(
        File.ReadAllBytes(builder.Configuration["DataProtection:CertificatePath"]!),
        builder.Configuration["DataProtection:CertificatePassword"]))
    .SetApplicationName("My.IdentityServer"); // identical on all instances, never change it

// 2. Shared signing key store
builder.Services.AddIdentityServer()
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
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly));
    });

var app = builder.Build();

app.UseIdentityServer();

app.MapGet("/", () => "IdentityServer is running");

app.Run();
```

Then create and apply the migrations for `PersistedGrantDbContext` and `DataProtectionKeysContext`.

**Alternative:** if you want to keep the file system store, point `options.KeyManagement.KeyPath` at a shared, durable volume (for example `/mnt/shared/keys`). You still need the shared Data Protection setup above.

## Cleaning up

- The signing keys already in each instance's local `keys` folder were encrypted with that instance's own key ring. They can't be read with the new shared key ring. Delete them (and the `keys` folder). Automatic key management creates a new shared key. Tokens signed with the old per-instance keys stop validating, and users may need to sign in again (a one-time event).
- Add `keys/` to `.gitignore`. Never commit it.
- Back up the signing key table and the Data Protection keys **together**, and keep the same application name.
