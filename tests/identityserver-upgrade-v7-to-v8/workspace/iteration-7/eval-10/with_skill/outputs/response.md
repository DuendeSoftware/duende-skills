# Upgrading 4 instances from 8.0 to 8.1: you can't do a rolling upgrade

**8.1 does not support rolling upgrades.** It changes stored data: there are new EF columns, and server-side sessions gain a `Version` used for optimistic concurrency. Running 8.0 and 8.1 against the same database at the same time isn't supported, and neither is downgrading. Plan a short maintenance window instead.

A blue-green deployment where both colors share **the same database** counts as a rolling upgrade, so it's also not supported. Blue-green with **separate databases** is fine.

## Procedure

1. **Prepare the build.**
   ```xml
   <PackageReference Include="Duende.IdentityServer" Version="8.1.0" />
   <PackageReference Include="Duende.IdentityServer.EntityFramework" Version="8.1.0" />
   ```
   - Remove any `Duende.UserManagement*` packages. User Management and Spaces are now part of `Duende.IdentityServer`.
   - If you use Duende Storage, update it to 2.0.0.
   - Replace `AddConfigurationStore`/`AddOperationalStore` (now obsolete) with `AddEntityFrameworkConfigurationStore`/`AddEntityFrameworkOperationalStore`.
   - Fix the compile changes: `HasPrevResults` → `HasPreviousResults`. A custom `IServerSideSessionStore.UpdateSessionAsync` now returns `Task<bool>`.
2. **Generate the two migrations:**
   ```bash
   dotnet ef migrations add Update_DuendeIdentityServer_v8_1_Sessions -c PersistedGrantDbContext -o Migrations/PersistedGrantDb
   dotnet ef migrations add Update_DuendeIdentityServer_v8_1_Clients  -c ConfigurationDbContext  -o Migrations/ConfigurationDb
   ```
   They come down to:
   ```sql
   ALTER TABLE [ServerSideSessions] ADD [Version] int NOT NULL DEFAULT (1);
   ALTER TABLE [Clients] ADD [MaxPrivateKeyJwtLifetime] int NULL;
   ```
   Generate an idempotent script (`dotnet ef migrations script --idempotent`) and test it against a copy of production.
3. **Maintenance window:**
   1. **Back up** the configuration and operational databases (and the Duende Storage database, if you have one).
   2. **Stop all 4 instances.** Drain them in the load balancer and show a maintenance page.
   3. **Apply the migrations.** If you use Duende Storage, run its 1.x → 2.0 migrations too; these can't be reversed.
   4. **Start the 8.1 instances.** Smoke-test login, token and refresh flows, then put them back in the load balancer.
4. **Rollback plan:** downgrading isn't supported. To go back to 8.0, **restore the backup** and redeploy 8.0. Any data written after the upgrade is lost.

## Things to know for multi-instance setups with server-side sessions

- The `Version` column is required. Without it, session reads and deletes fail and new sign-ins don't persist a session.
- Session updates now use optimistic concurrency, which is a good thing behind a load balancer. If you have a custom `IServerSideSessionStore`, `UpdateSessionAsync` must atomically compare the stored `Version` with the one submitted, write and increment it only if they match, and otherwise return `false`. `Version == 0` skips the check.
- **Session replacement** behavior changed. When a cookie is reused by a different user, only grants for clients coordinated with the user session (and grants for clients that no longer exist) are revoked. Third-party `offline_access` refresh tokens are kept. You can customize this with `ISessionReplacementService`.
- **Cookie paths** now follow `PathBase`. If you host under a path and use `__Host-` cookie names, rename them to `__Secure-`.
- `KeyManager` is no longer the default `IKeyManager` implementation. `CacheLockTimeout` is obsolete; use `KeyManagement.KeyCreationLockTimeout` instead. Make sure your shared data protection and signing-key storage still covers all instances.

Full guide: https://docs.duendesoftware.com/identityserver/upgrades/v8_0-to-v8_1/
