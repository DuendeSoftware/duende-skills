# Persisted grants can't be decrypted after upgrading to .NET 8

## What went wrong
Persisted grant data (and server-side sessions, signing keys under key management, etc.) is protected with **ASP.NET Core Data Protection**. Data Protection keys are isolated per *application discriminator*. Starting with **.NET 6+ / changed in .NET 7/8 behaviour**, the default application name derived from the content root path changed (e.g. trailing path separator handling), and when you move hosts/containers the default key ring location (user profile, `%LOCALAPPDATA%`, or in-memory in containers) also changes. Either way, the new app can't find or isn't allowed to use the keys that protected the old data, so `Unprotect` fails ("The key {..} was not found in the key ring" / "payload was invalid").

Common causes:
1. No explicit `SetApplicationName` — discriminator changed between versions/paths.
2. Key ring not persisted (default location differs, or ephemeral in container) or not shared across instances.
3. Key ring protected with machine-specific DPAPI/cert not available on the new host.

## Fix
Configure Data Protection explicitly, pointing at the **same** key ring the old app used and the **same** application name:

```csharp
builder.Services.AddDataProtection()
    .SetApplicationName("IdentityServerMigrationSample") // must match old discriminator
    .PersistKeysToFileSystem(new DirectoryInfo(@"\\shared\dp-keys"))   // or PersistKeysToDbContext / Azure Blob / Redis
    .ProtectKeysWithCertificate(cert);                     // optional, same cert as before
```

If the old app didn't set an application name, the discriminator was the content root path. In .NET 6 it was the path **without** trailing separator; in .NET 7+ it includes one, or vice-versa. Set `SetApplicationName` to exactly the old value (e.g. `"C:\\inetpub\\idsrv"` or `"/app"`) to read old data, then you can keep it fixed going forward.

Steps:
1. Locate the old key ring (file system folder, registry, DB) and make it available to the new app.
2. Set the exact application name used before.
3. Restart and verify grants/refresh tokens decrypt.
4. If the keys are irrecoverable: the persisted grants are lost — clear `PersistedGrants` (and server-side sessions); users re-authenticate and clients get new refresh tokens. Communicate this.

Going forward, always configure persisted, shared Data Protection with an explicit application name for IdentityServer, especially in multi-instance and container deployments. Also update the snippet: `AddDeveloperSigningCredential` should be replaced with key management or a real key; with key management the `Keys` table is also Data Protection-protected and suffers from the same issue.
