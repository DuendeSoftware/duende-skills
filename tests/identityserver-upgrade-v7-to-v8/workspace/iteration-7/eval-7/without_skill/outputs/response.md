# Checklist: upgrading IdentityServer v7.4 to v8.0

## 1. Prepare
- [ ] Read the v8 release notes and upgrade guide.
- [ ] Back up the database. Create a branch.
- [ ] Get a v8-compatible license key. v8 changes license validation and enforcement.

## 2. Target framework and packages
- [ ] Update `TargetFramework` to the version v8 requires (likely `net10.0`).
- [ ] Update `Duende.IdentityServer*` packages to 8.0.x, and `Microsoft.EntityFrameworkCore.SqlServer` to the matching EF Core major version.

```xml
<TargetFramework>net10.0</TargetFramework>
<PackageReference Include="Duende.IdentityServer" Version="8.0.0" />
<PackageReference Include="Duende.IdentityServer.EntityFramework" Version="8.0.0" />
<PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" Version="10.0.0" />
```

## 3. Code changes
- [ ] **IClock becomes TimeProvider.** Delete `CustomClock` and its registration. Inject `TimeProvider` and call `GetUtcNow()`.
- [ ] **Stores take a CancellationToken.** For example, `FindClientByIdAsync(string clientId, CancellationToken ct)`. Pass `ct` to EF.
- [ ] **Collections become IReadOnlyCollection<T>** in store return types. Materialise results with `ToListAsync`.
- [ ] **ICache<Client> is replaced by HybridCache-based caching.** Remove `CustomClientCache` and use `.AddClientStoreCache<T>()`. If you keep a custom cache, register it as a singleton, not transient.
- [ ] Remove `IAuthorizationParametersMessageStore` usage and use PAR instead.
- [ ] Profile service: handle a possibly null `context.Client`.
- [ ] Fix any remaining compiler errors and obsolete warnings.

Updated code:
```csharp
builder.Services.AddIdentityServer(o => o.EmitStaticAudienceClaim = true)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddClientStore<CustomClientStore>()
    .AddClientStoreCache<CustomClientStore>()
    .AddOperationalStore(o => o.ConfigureDbContext = b =>
        b.UseSqlServer(builder.Configuration.GetConnectionString("DefaultConnection")));

public class CustomClientStore(AppDbContext db) : IClientStore
{
    public Task<Client?> FindClientByIdAsync(string clientId, CancellationToken ct)
        => db.Clients.FirstOrDefaultAsync(c => c.ClientId == clientId, ct);
}
```
Also register `AppDbContext` (`AddDbContext<AppDbContext>`). It is missing from the current code.

## 4. Database
- [ ] Add migrations for `PersistedGrantDbContext` (and `ConfigurationDbContext` if you use it). Apply them, even if you don't use the new features.
- [ ] Generate idempotent scripts for production.

## 5. UI and host
- [ ] Update the Razor UI pages from the v8 template (namespaces and APIs changed).
- [ ] Check cookie and session settings, and the server-side sessions license requirements.

## 6. Test and deploy
- [ ] Test the login, logout, token, refresh, introspection and discovery flows end to end.
- [ ] Check that signing keys and data-protection keys are preserved.
- [ ] Run the migrations, then deploy, then monitor the logs for license or obsolete warnings.
