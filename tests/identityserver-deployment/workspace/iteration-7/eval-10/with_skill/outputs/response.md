# Active-active IdentityServer across two regions

Both symptoms come from state that isn't shared or consistent between the regions.

## 1. APIs reject tokens from the other region: inconsistent issuer
By default, `iss` comes from the request host. EU tokens therefore get `iss = https://eu.login.example.com` and US tokens get `iss = https://us.login.example.com`. An API configured with one authority rejects tokens from the other. Each region's JWKS also only holds its own signing keys.

**Fix:**
- Put **one public host name** (for example `login.example.com`) in front of both regions, using geo-DNS or a global load balancer. Forward the same host and path base through the proxy (ForwardedHeaders), so every instance resolves the same issuer.
- With a single issuer, you may also fix it explicitly:
```csharp
builder.Services.AddIdentityServer(options =>
{
    options.IssuerUri = "https://login.example.com";
});
```
- **Share the signing keys.** Both regions must use the same key store: the EF operational store or a shared `ISigningKeyStore`, not the per-instance file system. Then the JWKS for each issuer contains the keys that every region signs with. On 8.1+ with Duende Storage, key creation is coordinated across nodes (`KeyManagement.KeyCreationLockTimeout`). A shared EF or file store alone does **not** coordinate key creation.
- Share **Data Protection keys** with the same explicit `SetApplicationName(...)`. They protect signing keys at rest, grants and cookies, so a region can't decrypt the other region's keys without them.

```csharp
builder.Services.AddDataProtection()
    .PersistKeysToDbContext<DpKeysContext>()        // or Azure Blob/Redis (with persistence), shared by both regions
    .ProtectKeysWithCertificate(cert)
    .SetApplicationName("Example.IdentityServer");
```

## 2. invalid_grant on refresh tokens right after login: operational data not visible yet
Authorization codes and refresh tokens are written to the persisted grant store in one region's replica. The next request (code redemption or refresh) can land in the other region before replication has caught up. That region can't find the grant, so it returns `invalid_grant`.

Operational data must be visible to **every instance almost immediately**. Configuration data (clients and resources) can tolerate replication delay, but operational data can't.

**Options:**
- Use a single, synchronously consistent operational store across regions: one primary, a strongly consistent multi-region database, or synchronous replication.
- If you can't get synchronous consistency, **switch to active-passive / regional failover** with defined RPO/RTO. Don't accept eventual consistency for codes, refresh tokens, consent and server-side sessions.
- Session affinity per user/region alone is fragile: failover still breaks, and so do refresh tokens used later from another region.

## Also needed
- **Synchronize clocks** (NTP) on all nodes. On 8.1+, set each `Lease.CancelBeforeExpiry` higher than the maximum clock skew.
- Use a shared distributed cache (or a per-region cache that doesn't hold cross-request protocol state). The OIDC external-provider state, the JWT replay cache, PAR and device flow all need consistent state.
- Make every instance run the same build and configuration.
- Plan replication of the user store separately; it lives outside IdentityServer.
- **Licensing:** if both regions share the same configuration, operational data and authority, they count as one deployment.

## Checklist
| Need | Action |
|---|---|
| Consistent issuer | One public host name (or a fixed `IssuerUri`) |
| Signing keys | Shared key store |
| DP keys | Shared, same application name |
| Operational store | Synchronously visible across regions, or go active-passive |
| Clocks | NTP-synced |
