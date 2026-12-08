# Data Protection across 3 Kubernetes replicas

## What's wrong
ASP.NET Core Data Protection keys are by default stored on the local filesystem of each pod (and in containers often only in memory, lost on restart). Each replica has its own key ring, so a cookie, antiforgery token, state parameter or IdentityServer-protected payload (e.g. signing keys at rest, persisted grants protection, auth cookie) created on pod A can't be decrypted on pod B → intermittent `CryptographicException: The key {...} was not found in the key ring`.

IdentityServer's automatic key management also protects signing keys with Data Protection, so this can break token signing too.

## Fix
All replicas must share the same key ring (persistent storage) and the same application name, and keys must be encrypted at rest.

```csharp
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

// Option A: store keys in your database (EF Core)
builder.Services.AddDbContext<DataProtectionKeysContext>(o =>
    o.UseSqlServer(builder.Configuration.GetConnectionString("DefaultConnection")));

builder.Services.AddDataProtection()
    .SetApplicationName("identityserver")          // identical on all pods
    .PersistKeysToDbContext<DataProtectionKeysContext>()
    .ProtectKeysWithCertificate(LoadCert(builder.Configuration)); // encrypt at rest

// Option B: Azure
// .PersistKeysToAzureBlobStorage(new Uri(blobUri), new DefaultAzureCredential())
// .ProtectKeysWithAzureKeyVault(new Uri(keyId), new DefaultAzureCredential());

// Option C: Redis
// .PersistKeysToStackExchangeRedis(ConnectionMultiplexer.Connect("redis:6379"), "DataProtection-Keys");

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    // share IdentityServer's signing keys too
    .AddOperationalStore(o => o.ConfigureDbContext = b =>
        b.UseSqlServer(builder.Configuration.GetConnectionString("DefaultConnection")));

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();

static System.Security.Cryptography.X509Certificates.X509Certificate2 LoadCert(IConfiguration c) =>
    System.Security.Cryptography.X509Certificates.X509CertificateLoader.LoadPkcs12FromFile(
        c["DataProtection:CertPath"]!, c["DataProtection:CertPassword"]);

public class DataProtectionKeysContext(DbContextOptions<DataProtectionKeysContext> o)
    : DbContext(o), Microsoft.AspNetCore.DataProtection.EntityFrameworkCore.IDataProtectionKeyContext
{
    public DbSet<Microsoft.AspNetCore.DataProtection.EntityFrameworkCore.DataProtectionKey> DataProtectionKeys => Set<Microsoft.AspNetCore.DataProtection.EntityFrameworkCore.DataProtectionKey>();
}
```

Packages: `Microsoft.AspNetCore.DataProtection.EntityFrameworkCore` (or `Azure.Extensions.AspNetCore.DataProtection.Blobs` / `...Keys`, or `Microsoft.AspNetCore.DataProtection.StackExchangeRedis`).

Also:
- Create the migration for the keys table and run it before deploy.
- Mount the certificate via a Kubernetes Secret; same cert on all pods.
- Don't rely on sticky sessions as a workaround — restarts still lose keys.
- Use a shared store (Redis) for `IDistributedCache` too if you use server-side sessions/state caching.
