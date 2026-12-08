# Signing key creation across nodes (IdentityServer 8.1 + Duende Storage)

## How it works

In 8.1, when **Duende Storage's default instance** (or Spaces) is registered, automatic key management takes a **Storage-backed distributed lock** before creating or rotating signing keys (per space when Spaces is used). So when two of your four nodes start simultaneously after a rotation:

1. Both see that a new key is needed.
2. One acquires the distributed lock and creates the key; the other waits.
3. When the lock is released (or the wait times out) the waiting node **re-reads the key store** and uses the key that was just created instead of creating its own.

Without Duende Storage/Spaces, key creation only uses a **process-local** lock — a shared file system or EF key store alone does *not* coordinate creation between nodes, which is how duplicate keys used to appear.

## Settings

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.KeyManagement.RotationInterval  = TimeSpan.FromDays(90);
    options.KeyManagement.PropagationTime   = TimeSpan.FromDays(14);
    options.KeyManagement.RetentionDuration = TimeSpan.FromDays(14);

    // How long a node waits for the distributed key-creation lock (default 60s, must be > 0)
    options.KeyManagement.KeyCreationLockTimeout = TimeSpan.FromSeconds(60);

    // Obsolete in 8.1 - no effect with the default key manager; remove it
    // options.KeyManagement.CacheLockTimeout = ...;
});
```

- `KeyCreationLockTimeout`: on timeout the node re-reads the store and uses an existing usable key; if none exists, key retrieval fails (token issuance errors) — so don't set it too low.
- Keys are data-protected at rest (`DataProtectKeys = true`), so **all nodes must share the same ASP.NET Core Data Protection key ring and application name**, otherwise nodes can't read each other's keys.

## Caveats

- **Lease expiry:** if a node pauses (GC, VM freeze, debugger) beyond its lock lease while creating a key, another node may acquire the lock and also create one. You can get two keys and nodes may **briefly publish different JWKS**. It's self-healing, and `PropagationTime` announces new keys before use, but APIs may see a short inconsistency.
- **Clock skew:** keep node clocks in sync (NTP); lease/background job settings (`CancelBeforeExpiry`) must exceed clock skew between nodes.
- **Custom `ISigningKeyStore` with Spaces** must partition keys per space itself — there's no startup validation.
- Automatic key management only creates RSA (`RS*`/`PS*`) and ECDSA (`ES*`) keys; ML-DSA needs static keys.
- Background jobs (Storage purge, server-side session cleanup) are also coordinated across nodes with Duende Storage — tune via `Lease` (`BackgroundJobLeaseOptions`).
- Monitor with the `Duende.Storage` meter (`duende.storage.operation.count/.duration`) and the `Duende.IdentityServer` meter.

Docs: https://docs.duendesoftware.com/identityserver/fundamentals/key-management/
