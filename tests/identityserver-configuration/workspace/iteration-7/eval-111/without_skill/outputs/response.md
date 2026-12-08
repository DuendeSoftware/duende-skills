# Signing key creation across multiple nodes (IdentityServer 8.1, automatic key management)

## How it works
Automatic key management stores keys through `ISigningKeyStore` (here: Duende Storage, shared by all four nodes). Each node:
1. Loads keys from the shared store (and caches them for `KeyCacheDuration`).
2. If no active key exists, or a new key needs to be announced in advance of rotation, it creates a new key, protects it with ASP.NET Core Data Protection, and writes it to the store.
3. **Re-reads the store** after writing. It does not trust its own key. Every node then picks the *same* active key by a deterministic rule: the oldest key that is past its activation delay. So two nodes racing at startup may each create a key, but they agree on which one signs, and the extra key is harmless and simply ages out.
4. Uses a lock around creation inside a process. Coordination between nodes relies on the shared store plus the "re-read and pick deterministically" rule, and `InitializationSynchronizationDelay` gives other nodes time to write before a node decides.

New keys are announced (published in discovery/JWKS) for `PropagationTime` before they are used to sign, so APIs and other nodes pick them up first.

## Relevant settings
```csharp
builder.Services.AddIdentityServer(options =>
{
    var km = options.KeyManagement;
    km.Enabled = true;
    km.RotationInterval = TimeSpan.FromDays(90);
    km.PropagationTime = TimeSpan.FromDays(14);   // announce before use
    km.RetentionDuration = TimeSpan.FromDays(14); // keep after retirement
    km.KeyCacheDuration = TimeSpan.FromHours(24); // how long a node caches keys
    km.InitializationDuration = TimeSpan.FromMinutes(5);
    km.InitializationSynchronizationDelay = TimeSpan.FromSeconds(5);
    km.InitializationKeyCacheDuration = TimeSpan.FromMinutes(1);
    km.DataProtectKeys = true;
    km.SigningAlgorithms = new[] { new SigningAlgorithmOptions("RS256") { UseX509Certificate = false } };
});
```
- `InitializationDuration`/`InitializationKeyCacheDuration`: after a new key is created, nodes use a short cache for a while, so a race resolves within minutes rather than after a full `KeyCacheDuration`.
- `InitializationSynchronizationDelay`: the wait before re-reading the store after creating a key.

## Caveats
- **Data Protection must be shared.** All nodes need the same Data Protection key ring (persisted, e.g. to a DB, blob or Redis, and protected) and the same `ApplicationName`. Otherwise a node can't unprotect a key written by another node, and it may keep creating new ones or fail.
- **The shared store must be strongly consistent.** A store with eventual reads (replica lag) reduces the effectiveness of the re-read step.
- **Clock skew.** Activation and expiry are time-based, so keep node clocks in sync with NTP.
- **Cache duration and propagation.** Keep `PropagationTime` well above `KeyCacheDuration` and above the JWKS cache of your APIs, or some verifiers won't know the new key in time.
- Extra keys from races are normal and get cleaned up after expiry and retention. Don't delete keys manually while nodes may still use them.
- Key management needs a license (Business edition or higher). Check that every node runs the same version and options.
- If you use static signing keys (`AddSigningCredential`) together with automatic keys, decide explicitly which one signs.
