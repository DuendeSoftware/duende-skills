# Automatic key management (ES256 + RS256) and Data Protection

`AddDeveloperSigningCredential()` writes an RSA key to `tempkey.jwk` on each node. In a load-balanced deployment, each node then has a different key, and the key is never rotated. Replace it with Duende IdentityServer's automatic key management. That feature needs the Business edition or higher.

Automatic signing keys are encrypted at rest with ASP.NET Core Data Protection. So every node must share the **same Data Protection key ring and application name**, or other nodes can't decrypt the signing keys, and cookies and state fail between nodes.

## Program.cs

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.IdentityModel.Tokens;
using Serilog;

var builder = WebApplication.CreateBuilder(args);

builder.Host.UseSerilog((ctx, lc) => lc
    .WriteTo.Console()
    .ReadFrom.Configuration(ctx.Configuration));

// ---- Data Protection: shared key ring for all nodes ----
builder.Services.AddDataProtection()
    .SetApplicationName("identity.example.com")            // must be identical on every node
    .PersistKeysToFileSystem(new DirectoryInfo("/var/identity/dp-keys"));
    // Protect the keys at rest as well, e.g.:
    // .ProtectKeysWithCertificate(cert)
    // .ProtectKeysWithAzureKeyVault(...) / AWS KMS equivalent

builder.Services.AddIdentityServer(options =>
    {
        options.KeyManagement.Enabled = true;

        // ES256 first = used for signing by default; RS256 also published/available
        options.KeyManagement.SigningAlgorithms = new[]
        {
            new SigningAlgorithmOptions(SecurityAlgorithms.EcdsaSha256),
            new SigningAlgorithmOptions(SecurityAlgorithms.RsaSha256) { UseX509Certificate = false }
        };

        options.KeyManagement.RotationInterval   = TimeSpan.FromDays(90);
        options.KeyManagement.PropagationTime    = TimeSpan.FromDays(14);
        options.KeyManagement.RetentionDuration  = TimeSpan.FromDays(14);

        // Keep retired keys out of discovery once retention ends
        options.KeyManagement.DeleteRetiredKeys = true;

        // Signing-key store location (shared by all nodes) – file system or EF operational store
        options.KeyManagement.KeyPath = "/var/identity/signing-keys";
        // Keys are Data Protection–encrypted by default; keep it that way:
        options.KeyManagement.DataProtectKeys = true;
    })
    // .AddDeveloperSigningCredential()  <-- removed
    .AddInMemoryIdentityResources(/* unchanged */)
    .AddInMemoryApiScopes(/* unchanged */)
    .AddInMemoryClients(/* unchanged */);
    // In production prefer .AddOperationalStore(...) — signing keys are then stored in the DB
    // and KeyPath is not needed.

builder.Services.AddRazorPages();

var app = builder.Build();
// ... pipeline unchanged
```

## Per-client algorithm (fallback)

Clients and APIs that can't validate ES256 can ask for RS256:

```csharp
new Client
{
    ClientId = "internal.api.consumer",
    // ...
    AllowedIdentityTokenSigningAlgorithms = { SecurityAlgorithms.RsaSha256 }
}

new ApiResource("legacy-api")
{
    AllowedAccessTokenSigningAlgorithms = { SecurityAlgorithms.RsaSha256 }
}
```

Both keys are always published in the JWKS. Resources and clients without a restriction get ES256.

## How the timings fit together

- **Propagation (14 days).** A new key is published in discovery 14 days before it is used for signing, so every relying party's JWKS cache picks it up first.
- **Rotation (90 days).** The key is the active signing key for this long.
- **Retention (14 days).** After retirement, the key stays published for 14 days, so tokens it already signed still validate. Your longest token or refresh-issued artifact must be well under 14 days. It is: 1 hour access tokens.
- Propagation must be shorter than the rotation interval, and longer than the longest JWKS cache time of any API.

## Deployment checklist

- `/var/identity/dp-keys` (and `/var/identity/signing-keys` if you use the file store) must be **shared storage** mounted on every node (NFS/EFS) and persistent across redeploys. Grant read/write only to the app's user (`chmod 700`).
- Use the **same `SetApplicationName`** everywhere. Otherwise the key rings are isolated.
- Encrypt Data Protection keys at rest (`ProtectKeysWith...`). On Linux, file-system keys are stored unencrypted by default, and the logs warn about it.
- Back up both directories. Losing the DP key ring makes the signing keys unreadable, and IdentityServer would generate new ones. Tokens in flight would then fail.
- Check that you have a Business or Enterprise license. Automatic key management is not in Starter.
- After deployment, check `/.well-known/openid-configuration/jwks`. It should show an `EC` key (`alg: ES256`) and an `RSA` key (`alg: RS256`).
- Make sure downstream APIs accept ES256. `Microsoft.IdentityModel` does by default, but some older libraries don't.
