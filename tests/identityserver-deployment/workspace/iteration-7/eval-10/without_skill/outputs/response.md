# Active-active IdentityServer in two regions

## Causes
1. **Different issuers.** IdentityServer derives `iss` from the host name, so EU tokens have `iss=https://eu.login.example.com` and US tokens `https://us.login.example.com`. APIs configured with one authority reject tokens from the other (issuer validation fails), and refresh tokens/codes are tied to the issuing instance's view.
2. **Different signing keys.** With automatic key management, each region creates its own keys (stored in its own DB replica, protected with its own Data Protection keys). APIs fetching JWKS from one region don't know the other region's keys.
3. **Replication lag of the operational store.** Refresh tokens/codes (persisted grants) are written in one region; if the next request hits the other region before the replica has it (or the replica is read-only/async), you get `invalid_grant` right after login. Refresh-token rotation (OneTimeOnly) makes it worse: the consumed/new token may not have replicated.
4. **Data Protection not shared** → cookies/state from one region can't be read in the other.

## What to change
- **Single issuer**: set the same `IssuerUri` in both regions and, ideally, put one global hostname (login.example.com) in front via GeoDNS/Front Door with region affinity.
```csharp
builder.Services.AddIdentityServer(o =>
{
    o.IssuerUri = "https://login.example.com";
    // with static keys you can disable auto key management:
    o.KeyManagement.Enabled = false;
})
.AddSigningCredential(LoadSharedSigningCert())        // same key in both regions (from Key Vault)
.AddValidationKey(LoadPreviousSigningCert())          // during rotation
.AddConfigurationStore(...)
.AddOperationalStore(...);
```
  Or keep automatic key management but make both regions share the same signing key store and Data Protection key ring.
- **Shared Data Protection**: same application name and same key ring (e.g. one Blob Storage + Key Vault key replicated, not per-region keys).
```csharp
builder.Services.AddDataProtection()
    .SetApplicationName("identityserver")
    .PersistKeysToAzureBlobStorage(...)
    .ProtectKeysWithAzureKeyVault(...);
```
- **Operational store consistency**: persisted grants need read-your-writes. Options: a multi-region strongly consistent DB (or write to a single primary), or **sticky routing** so a user/client stays in one region for the lifetime of the grant. Async read replicas are not suitable for the persisted grant store.
- Consider refresh token `RefreshTokenUsage = ReUse` (with sliding expiration) to reduce rotation races, and set `PersistentGrantOptions`/`ConsumedTokenCleanupDelay` to tolerate retries.
- **APIs**: use the single authority/issuer; if you must keep two issuers temporarily, configure `ValidIssuers` with both and ensure JWKS contains both regions' keys.
- Shared distributed cache (or per-region with affinity) for PAR, DPoP replay, OIDC state.
