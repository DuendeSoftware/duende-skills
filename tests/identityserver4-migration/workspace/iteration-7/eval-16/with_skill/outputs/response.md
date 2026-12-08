# IdentityServer4 4.1.2 → latest Duende IdentityServer (v8.1): packages, registration and EF schema

You're on 4.1.2, so you don't need the v3 → v4 stage.

## Framework and packages
```xml
<TargetFramework>net10.0</TargetFramework>
...
<PackageReference Include="Duende.IdentityServer" Version="8.1.*" />
<PackageReference Include="Duende.IdentityServer.EntityFramework" Version="8.1.*" />
<PackageReference Include="Duende.IdentityServer.AspNetIdentity" Version="8.1.*" />  <!-- if used -->
<PackageReference Include="Duende.IdentityModel" Version="8.0.*" />                  <!-- replaces IdentityModel -->
<PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" Version="10.0.*" />
<PackageReference Include="Microsoft.EntityFrameworkCore.Design" Version="10.0.*" PrivateAssets="all" />
```
Remove all the `IdentityServer4*` and `IdentityModel` packages. Namespaces: `IdentityServer4.*` → `Duende.IdentityServer.*` and `IdentityModel` → `Duende.IdentityModel`.

## Registration changes
```csharp
builder.Services.AddIdentityServer(options =>
    {
        options.LicenseKey = builder.Configuration["IdentityServer:LicenseKey"];
        options.IssuerUri  = "<same issuer as IS4>"; // preserve
    })
    .AddEntityFrameworkConfigurationStore(o =>      // was AddConfigurationStore (obsolete in 8.1)
        o.ConfigureDbContext = b => b.UseSqlServer(cs, s => s.MigrationsAssembly(migrationsAssembly)))
    .AddEntityFrameworkOperationalStore(o =>        // was AddOperationalStore (obsolete in 8.1)
        o.ConfigureDbContext = b => b.UseSqlServer(cs, s => s.MigrationsAssembly(migrationsAssembly)));
    // remove AddDeveloperSigningCredential → automatic key management (Standard add-on/Advanced)
    // or AddSigningCredential(cert) on Community/Lite
```
- The old `AddConfigurationStore`/`AddOperationalStore` still work but are marked `[Obsolete]`, so they break builds that treat warnings as errors.
- Server-side sessions stay **off** unless you call `.AddServerSideSessions()`. The table is created anyway. You don't use a custom `IServerSideSessionStore`, so the 8.1 `UpdateSessionAsync` → `Task<bool>` change doesn't affect you.
- If you have any **custom** stores or services: every method now takes a `CancellationToken cancellationToken`, `IClientStore` needs `GetAllClientsAsync`, and decorators of `ISecretValidator`/`ISecretsListValidator` must forward the `SecretValidationContext` overload.
- Add `AddDataProtection().PersistKeysToDbContext<...>().SetApplicationName("<old discriminator>")` so existing grants and the new `Keys` table can be decrypted.

## EF schema migrations
```bash
dotnet ef migrations add UpdateToDuende_v8_1 -c PersistedGrantDbContext -o Data/Migrations/IdentityServer/PersistedGrantDb
dotnet ef migrations add UpdateToDuende_v8_1 -c ConfigurationDbContext  -o Data/Migrations/IdentityServer/ConfigurationDb
dotnet ef database update -c PersistedGrantDbContext
dotnet ef database update -c ConfigurationDbContext
```
Back up first and review the generated `Up()`. **Don't do a rolling upgrade.** Stop all instances that share the DB, migrate, then start them again.

### PersistedGrantDbContext (operational)
- **`Keys`**: automatic key management
- **`ServerSideSessions`**: created even though you don't use it. Includes the 8.1 **`Version`** column (int, NOT NULL, default `1`) for optimistic concurrency.
- **`PushedAuthorizationRequests`**: PAR
- **`SamlSigninStates`, `SamlLogoutSessions`, `SamlLogoutSessionRequestIndices`**: SAML IdP state, only used if you turn the SAML feature on
- New or adjusted indexes on `PersistedGrants`/`DeviceCodes` (for example `ConsumedTime`)

### ConfigurationDbContext
- **`IdentityProviders`**: dynamic OIDC providers
- **`Saml*` tables** (`SamlServiceProviders`, `SamlSingleLogoutServices`, ...): only needed for the SAML IdP
- **`Clients`** new columns:
  - `InitiateLoginUri`, `CoordinateLifetimeWithUserSession`
  - DPoP: `RequireDPoP`, `DPoPValidationMode`, `DPoPClockSkew`
  - PAR: `RequirePushedAuthorization`, `PushedAuthorizationLifetime`
  - CIBA: `CibaLifetime`, `PollingInterval`
  - **8.1: `MaxPrivateKeyJwtLifetime`** (nullable int)
- **`ApiResources.RequireResourceIndicator`**
- Timestamp columns (`Created`/`Updated`/`LastAccessed`/`NonEditable`) on resources and scopes
- **Unique constraints on child tables** (redirect URIs, scopes, claims, ...). Remove any duplicate rows first, or the index creation fails.
- `RedirectUri` (and post-logout redirect) column length goes **from 2000 to 400**. Check for longer values.

## Then
- Configure the license key: choose the edition by counting interactive and client_credentials clients.
- Migrate the signing keys: keep the old key with `AddValidationKey` while it's still in use.
- Update the UI: `dotnet new duende-is-ui`, or fix the namespaces.
- Verify discovery (the issuer must be unchanged) and test token issuance and validation end to end.
