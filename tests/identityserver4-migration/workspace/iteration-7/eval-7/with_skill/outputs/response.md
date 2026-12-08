# Persisted grants can't be decrypted after the .NET 6 → .NET 8 upgrade

## What went wrong
The `Data` column of persisted grants (refresh tokens, reference tokens, consent, codes) and the managed signing keys are protected with **ASP.NET Core Data Protection**. Data Protection isolates keys by an **application discriminator**. If you don't set one, it defaults to the **content root path**, and that default changed between .NET versions:

- .NET 3.1–5: content root **without** a trailing separator
- **.NET 6: content root *with* a trailing separator** (e.g. `/app/`)
- **.NET 7+: back to no trailing separator** (e.g. `/app`)

Your old app on .NET 6 protected the data under `"/app/"`, and .NET 8 now uses `"/app"`. That's a different discriminator, so the keys are effectively different and nothing decrypts. A changed deployment path, or keys stored only in memory or in a container's local profile, causes the same symptom.

(Your `Startup.cs` doesn't call `AddDataProtection()` at all, so you're relying on both the default application name and the default key storage.)

## Fix
Set the application name **explicitly**, to the value the old deployment used, and persist the keys somewhere that survives restarts:

```csharp
builder.Services.AddDataProtection()
    .SetApplicationName("/app/")   // the exact .NET 6 content-root value (with trailing slash) to read old data
    .PersistKeysToDbContext<DataProtectionKeyContext>(); // or FileSystem / AzureBlobStorage / Redis
    // .ProtectKeysWithCertificate(cert)  // recommended at rest
```

- Find the old value: it's the content root of the .NET 6 app, *including* the trailing separator (for example `C:\inetpub\identity\` or `/app/`).
- From now on, keep that explicit name for good. It no longer changes when you upgrade .NET or move to a different deployment path.
- Make sure the **same key ring** the old app used is available: the same directory, blob or DB table. If the old keys were only in memory or in an ephemeral container filesystem, they're gone. In that case existing grants can't be recovered: users have to sign in again and clients have to get new refresh tokens. Clean up the unreadable rows (for example with token cleanup).
- If you use automatic key management, the signing keys in the `Keys` table are data-protected too. After the fix they decrypt again. If they can't, IdentityServer creates new keys, and clients pick them up from JWKS.

## Prevent it in future
- Always use `SetApplicationName("YourIdentityServer")` and persistent key storage in production. If you pick a *new* fixed name now, all existing data becomes unreadable once more. So for continuity, reuse the old discriminator.
- All instances behind a load balancer must share the same key ring and application name.
- Run the Migration Analysis Tool before an upgrade. It reports the application name and the repository type, and flags `(not set)` as well as path-based discriminators.
