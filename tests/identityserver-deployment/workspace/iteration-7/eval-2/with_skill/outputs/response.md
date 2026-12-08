# CryptographicException with 3 replicas: Data Protection keys aren't shared

## What's going wrong
With no configuration, ASP.NET Core Data Protection creates keys **locally in each pod**: in the container file system, or in memory. These keys are also ephemeral, so they're lost when a pod restarts. Data protected by pod A can't be read by pod B or C. That includes cookies, anti-forgery tokens, external OIDC `state`, persisted grants, server-side sessions, and **IdentityServer's automatic signing keys at rest**. Whenever the load balancer sends a follow-up request to another pod, it fails with:

- `CryptographicException: The key {id} was not found in the key ring`
- `Error unprotecting key with kid {Signing Key ID}`

Data Protection is a cross-cutting concern for **all** Duende SDKs (IdentityServer, BFF and so on). See https://docs.duendesoftware.com/general/data-protection/

## Fix
1. Persist keys to **durable, shared** storage.
2. Protect the keys at rest.
3. Set an **explicit application name** that is the same on every replica.
4. Share IdentityServer's signing keys as well. They are a different set of keys, but they have the same problem.

```xml
<PackageReference Include="Microsoft.AspNetCore.DataProtection.EntityFrameworkCore" Version="10.0.0" />
```

```csharp
using Duende.IdentityServer;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.DataProtection.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore;
using System.Security.Cryptography.X509Certificates;

var builder = WebApplication.CreateBuilder(args);
var cs = builder.Configuration.GetConnectionString("DefaultConnection");

builder.Services.AddDbContext<DataProtectionKeysContext>(o => o.UseSqlServer(cs));

builder.Services.AddDataProtection()
    .PersistKeysToDbContext<DataProtectionKeysContext>()   // shared by all 3 replicas
    .ProtectKeysWithCertificate(
        X509CertificateLoader.LoadPkcs12FromFile("/certs/dp.pfx",
            builder.Configuration["DataProtection:CertPassword"]))  // mount from a K8s secret
    .SetApplicationName("MyCompany.IdentityServer");

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    // shares persisted grants AND signing keys (ISigningKeyStore) across pods
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(cs,
            sql => sql.MigrationsAssembly(typeof(Program).Assembly.FullName));
        options.EnableTokenCleanup = true;
    });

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

Other ways to persist keys: `PersistKeysToAzureBlobStorage` with `ProtectKeysWithAzureKeyVault`, `PersistKeysToAWSSystemsManager`, or `PersistKeysToStackExchangeRedis`. **If you use Redis, enable RDB/AOF persistence**, or a Redis restart wipes the keys.

## Kubernetes notes
- **Don't** use `PersistKeysToFileSystem` on a pod-local path or emptyDir. If you use the file system at all, it must be a ReadWriteMany volume shared by every pod.
- Make sure no dev `~/keys` folder (dev signing keys) is copied into the image. Exclude it from source control and the build.
- Use the same application name in every environment that must share keys, and different names where keys must be isolated.
- Consider a key escrow sink so you can back up and recover the key ring.
- If you rely on sticky sessions to hide the problem, it comes back on every pod restart or scale event. Fix the key sharing instead.

## Data Protection keys vs signing keys
| | Data Protection keys | Signing keys |
|---|---|---|
| Purpose | Encrypt cookies, state, grants, keys at rest | Sign JWTs |
| Type | Symmetric | Asymmetric (public keys in JWKS) |
| Sharing | `.PersistKeysTo...()` | `AddOperationalStore()` / `ISigningKeyStore` |

All 3 replicas need both.
