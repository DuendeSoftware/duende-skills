# Automatic key management (ES256 + RS256) and Data Protection

`AddDeveloperSigningCredential()` writes an RSA key to `tempkey.jwk` on local disk. Every instance gets a different key, it never rotates, and the file is unprotected. Swap it for Automatic Key Management, backed by Data Protection keys that all instances share.

## Program.cs

```csharp
using System.Security.Cryptography.X509Certificates;
using Duende.IdentityServer;
using Duende.IdentityServer.Configuration;
using Duende.IdentityServer.Models;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.IdentityModel.Tokens;
using Serilog;

var builder = WebApplication.CreateBuilder(args);

builder.Host.UseSerilog((ctx, lc) => lc
    .WriteTo.Console()
    .ReadFrom.Configuration(ctx.Configuration));

// --- Data Protection: shared, durable, encrypted, fixed app name ---
builder.Services.AddDataProtection()
    .PersistKeysToFileSystem(new DirectoryInfo("/var/identity/dp-keys"))
    .ProtectKeysWithCertificate(LoadDataProtectionCertificate(builder.Configuration))
    .SetApplicationName("identity-server");

builder.Services.AddIdentityServer(options =>
    {
        // Automatic key management (on by default; explicit for clarity)
        options.KeyManagement.Enabled = true;

        options.KeyManagement.RotationInterval  = TimeSpan.FromDays(90);
        options.KeyManagement.PropagationTime   = TimeSpan.FromDays(14);  // announced in JWKS before use
        options.KeyManagement.RetentionDuration = TimeSpan.FromDays(14);  // kept in JWKS after retirement
        options.KeyManagement.DeleteRetiredKeys = true;

        // Signing keys are encrypted at rest with Data Protection
        options.KeyManagement.DataProtectKeys = true;

        // Shared, durable location for signing keys (all instances)
        options.KeyManagement.KeyPath = "/var/identity/keys";

        // First algorithm = default for tokens; RS256 kept for clients that can't do ECDSA
        options.KeyManagement.SigningAlgorithms = new[]
        {
            new SigningAlgorithmOptions(SecurityAlgorithms.EcdsaSha256),
            new SigningAlgorithmOptions(SecurityAlgorithms.RsaSha256) { UseX509Certificate = true }
        };
    })
    // REMOVED: .AddDeveloperSigningCredential()
    .AddInMemoryIdentityResources(/* unchanged */)
    .AddInMemoryApiScopes(/* unchanged */)
    .AddInMemoryClients(/* unchanged */);

builder.Services.AddRazorPages();

var app = builder.Build();
// ... pipeline unchanged ...
app.Run();

static X509Certificate2 LoadDataProtectionCertificate(IConfiguration config)
{
    // e.g. from a mounted secret / Key Vault; never commit the PFX
    var path = config["DataProtection:CertificatePath"]
        ?? throw new InvalidOperationException("DataProtection:CertificatePath not configured");
    var password = config["DataProtection:CertificatePassword"];
    return X509CertificateLoader.LoadPkcs12FromFile(path, password);
}
```

## How the timings play out
- A new key is **created 14 days before** the current one reaches 90 days and published in the JWKS (propagation), so APIs and clients have cached it before it signs anything.
- At 90 days it **becomes the signing key**.
- The old key **stays in the JWKS for 14 more days** (retention), so tokens it signed can still be validated. 14 days covers any access/identity token lifetime you have here (max 8 h now, which should drop to ≤ 5 min anyway). Then it's deleted.
- Both ES256 and RS256 keys are kept and rotated independently. Tokens are signed with ES256 unless a client/API resource asks for RS256 via `AllowedIdentityTokenSigningAlgorithms` / `ApiResource.AllowedAccessTokenSigningAlgorithms`.

## Things to get right
- **`/var/identity/dp-keys` and `/var/identity/keys` must be shared, durable storage** mounted on every instance (NFS/EFS/Azure Files, a persistent volume), not container-local disk. If Data Protection keys are lost, the signing keys, cookies, persisted grants and server-side sessions can't be decrypted any more. If keys aren't shared, instances create conflicting signing keys.
- Better for multiple instances: use the **EF Core operational store** for signing keys (`AddOperationalStore` + `ISigningKeyStore`) and `PersistKeysToDbContext` for Data Protection. That avoids file locking and concurrency issues; on a file share, lock down permissions to the app's service account (`chmod 700`).
- **Same `SetApplicationName`** on every instance, or they can't read each other's protected data.
- **Encrypt DP keys at rest** (`ProtectKeysWithCertificate`, or Key Vault / KMS). Unencrypted files on a share are equivalent to plaintext signing keys.
- **Licensing (v8):** Automatic Key Management needs a license with that entitlement. In v8 a license that's present but lacks it **throws at startup**. Use the production license in staging to catch this.
- **ES256 compatibility:** check every API and client library validates ES256 (current Microsoft.IdentityModel does). RS256 is kept for older consumers.
- **Migration:** after deploying, tokens signed by the old developer key fail validation once APIs refresh the JWKS. Plan for users to log in again, or briefly add the old key with `AddValidationKey` until its tokens expire.
- APIs should fetch keys from the discovery/JWKS endpoint (default `Microsoft.IdentityModel` refresh behavior), never pin a key.
