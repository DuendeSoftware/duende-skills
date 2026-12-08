# What Spaces isolate, and what they don't

**Isolated per space automatically:**
- Persisted configuration and operational data (clients, resources, grants, server-side sessions, keys stored in operational storage), stored in each space's own Duende Storage pool
- Data Protection, through `PartitionDataProtection = true` (the default)
- `HybridCache` created through `IHybridCacheFactory`
- Cookies, which are path-scoped per space
- The issuer, which is inferred per space as long as `IssuerUri` is unset

**Not isolated. Review these yourself:** signing credentials, external caches, telemetry, rate limits, custom services, email delivery, and user databases that don't use `IStorageFactory`.

## Your plan, item by item

### Shared signing keys: allowed, but understand the trade-off
- `AddSigningCredential`, `AddDeveloperSigningCredential`, and automatic key management with the file-system store are all shared across spaces. You'll see a startup warning.
- What this means: a token signed in space A also **passes signature validation** against space B's keys. Only `iss` and `aud` keep them apart. Every API must strictly validate issuer and audience.
- Recommendation: use automatic key management with `AddOperationalStorage()` so keys are stored **per space**. A custom `ISigningKeyStore` must partition by `SpaceId` itself.

### Shared Data Protection keys: fine
Sharing the key ring is expected, for example in a web farm. Spaces add the purpose chain `space` + space ID on top, so values protected in one space can't be unprotected in another. **Keep `PartitionDataProtection` on.** Turning it off after go-live makes existing protected data unreadable. Register your own `IDataProtectionProvider` (singleton) **before** `AddSpaces`. Use `GetUnpartitioned()` only for data that every space must read.

### Shared Redis cache: not isolated
A plain `IDistributedCache` or Redis connection is **not** space-aware. Choose one:
- Use `HybridCache` through `IHybridCacheFactory`, which is partitioned per space, or
- Put the space into every key yourself:
```csharp
public sealed class TenantCache(IDistributedCache cache, ISpaceContextAccessor spaces)
{
    private string Key(string k) => $"space:{spaces.GetSpaceId()}:{k}";
    public Task<byte[]?> GetAsync(string k, CancellationToken ct) => cache.GetAsync(Key(k), ct);
    public Task SetAsync(string k, byte[] v, DistributedCacheEntryOptions o, CancellationToken ct)
        => cache.SetAsync(Key(k), v, o, ct);
}
```

### One shared user database: not isolated, needs a decision
Your user database isn't space-aware unless it uses `IStorageFactory`. Duende User Management **does** store users per space by default, and there is no switch to share only the users. Your options:
- Scope every user query explicitly by `SpaceId`, using `ISpaceContextAccessor` in your user store, so tenant A can't sign in as a tenant B user. Or
- If you really want one global user directory, the same users in every tenant, treat it as a deliberate architecture choice. Consider whether Spaces fits at all, or use separate deployments or databases per tenant group.

### Also check
- Telemetry and logs: tag them with the space ID, and watch for PII leaking between tenants.
- Rate limits: partition them per space.
- Email delivery: templates and sender per tenant.
- Admin authorization: limit admins to their own space.
- Forwarded headers: accept them only from known proxies.
