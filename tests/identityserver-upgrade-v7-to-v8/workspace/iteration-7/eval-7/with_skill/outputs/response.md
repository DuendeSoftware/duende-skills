# IdentityServer v7.4 → v8.0 upgrade checklist

All v8 breaking changes show up as compile errors, so the build tells you where to look. Most of the migration is mechanical.

## Checklist

1. ☐ **Change the TFM to `net10.0`.** v8 requires .NET 10. Also update the `Microsoft.EntityFrameworkCore.*` packages to 10.x.
2. ☐ **Update every `Duende.*` package to the latest stable 8.x** from NuGet (8.0.1 at the time of writing; don't hard-code it).
3. ☐ **Run the EF migrations for both contexts**, even if you don't use SAML:
   ```bash
   dotnet ef migrations add Update_DuendeIdentityServer_v8_0 -c ConfigurationDbContext -o Migrations/ConfigurationDb
   dotnet ef database update -c ConfigurationDbContext          # 8 SAML tables
   dotnet ef migrations add Update_DuendeIdentityServer_v8_0_Saml -c PersistedGrantDbContext -o Migrations/PersistedGrantDb
   dotnet ef database update -c PersistedGrantDbContext         # 3 SAML session tables
   ```
4. ☐ **Replace `ICache<T>` with the keyed `HybridCache`** (`[FromKeyedServices("ConfigurationStoreCache")]`). `CacheLockTimeout` is obsolete.
5. ☐ **Replace `IClock` with `TimeProvider`.** `UtcNow` becomes `GetUtcNow()`.
6. ☐ **Add `CancellationToken ct` to every async store and service method** (`IClientStore`, `IResourceStore`, `IPersistedGrantStore`, `IDeviceFlowStore`, `ICorsPolicyService`, `IProfileService`, ...) and pass it through.
7. ☐ **Remove `ICancellationTokenProvider`.**
8. ☐ **Implement `IClientStore.GetAllClientsAsync(CancellationToken)`**, which returns `IAsyncEnumerable<Client>`.
9. ☐ **`IRefreshTokenService`**: use `CreateRefreshTokenAsync(RefreshTokenCreationRequest, ct)` / `UpdateRefreshTokenAsync(RefreshTokenUpdateRequest, ct)`.
10. ☐ **Remove `IAuthorizationParametersMessageStore`** and use PAR instead.
11. ☐ **Change `IEnumerable<T>` return types to `IReadOnlyCollection<T>`** (nine interfaces, including `IResourceStore`).
12. ☐ **Fix the DPoP type names**: `DPoPProofValidatonContext/Result` becomes `DPoPProofValidationContext/Result`. Also, `DPoPExtensions` is now `DPoPServiceCollectionExtensions`.
13. ☐ **Licensing**: `IdentityServerLicense.Current` becomes `LicenseInformation.Current`, and `LicenseEdition` becomes `EntitledSkus`. Server-Side Sessions, Automatic Key Management and SAML now **throw at startup** if your license doesn't include them.
14. ☐ **Rename `AuthorizationError` to `InteractionError`.**
15. ☐ **Rename `DenyAuthorizationAsync` to `DenyAuthenticationAsync`.**
16. ☐ **In `ProfileDataRequestContext` / `IsActiveContext`, `.Client` becomes `.Application`** (`IConnectedApplication?`, use `.Identifier`). Handle SAML callers.
17. ☐ **`ITokenValidator.ValidateAccessTokenAsync(token, expectedScope, ct)`.**
18. ☐ **Move the `options.Preview.*` settings** to `options.Discovery.*` and `options.StrictClientAssertionAudienceValidation`.
19. ☐ **EF `IdentityProviderStore` constructor**: add an `IIdentityProviderFactory`.
20. ☐ **`IUserSession`**: add `AddSamlSessionAsync`, `GetSamlSessionListAsync` and `RemoveSamlSessionAsync` (no-ops if you don't use SAML).
21. ☐ **`PersistedGrantFilter.ClientIds/Types` are now non-nullable.** Replace null checks with `.Count > 0`.
22. ☐ **Fix nullable reference type warnings.** All assemblies now have NRT enabled.
23. ☐ **Review the behavior changes**: POST redirects now return 303, secret-validation failures log at Debug (update your alerts), device-flow "remember consent" is gone, and the license key is read from `Duende:IdentityServer:LicenseKey` in configuration.
24. ☐ **Build, run and test**: login, token, refresh and logout flows, against a migrated copy of the database.

## Applied to your project

**csproj**
```xml
<TargetFramework>net10.0</TargetFramework>
<PackageReference Include="Duende.IdentityServer" Version="8.0.1" />
<PackageReference Include="Duende.IdentityServer.EntityFramework" Version="8.0.1" />
<PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" Version="10.0.0" />
```

**Program.cs (changed parts)**
```csharp
using System.Runtime.CompilerServices;

// registrations
builder.Services.AddTransient<IClientStore, CustomClientStore>();
// IClock removed: TimeProvider.System is registered by IdentityServer.
// To customise: builder.Services.AddSingleton<TimeProvider, CustomTimeProvider>();
// ICache<Client> removed: IdentityServer uses the keyed HybridCache ("ConfigurationStoreCache").
// If you want client caching: .AddClientStoreCache<CustomClientStore>()

public class CustomClientStore : IClientStore
{
    private readonly AppDbContext _db;
    public CustomClientStore(AppDbContext db) => _db = db;

    public async Task<Client?> FindClientByIdAsync(string clientId, CancellationToken ct) =>
        await _db.Clients.FirstOrDefaultAsync(c => c.ClientId == clientId, ct);

    public async IAsyncEnumerable<Client> GetAllClientsAsync(
        [EnumeratorCancellation] CancellationToken ct)
    {
        await foreach (var c in _db.Clients.AsNoTracking().AsAsyncEnumerable().WithCancellation(ct))
            yield return c;
    }
}

// Only if you need non-system time:
public class CustomTimeProvider : TimeProvider
{
    public override DateTimeOffset GetUtcNow() => DateTimeOffset.UtcNow;
}

// Anything that consumed the cache directly:
public class ClientLookup([FromKeyedServices("ConfigurationStoreCache")] HybridCache cache, IClientStore store)
{
    public async Task<Client?> GetAsync(string id, CancellationToken ct) =>
        await cache.GetOrCreateAsync($"client:{id}",
            async t => await store.FindClientByIdAsync(id, t),
            new HybridCacheEntryOptions { Expiration = TimeSpan.FromMinutes(5) },
            cancellationToken: ct);
}
```

Delete `CustomClock` and `CustomClientCache`.

## Common pitfalls

- Skipping the EF migration. Missing SAML tables cause runtime failures.
- Injecting `HybridCache` without the `"ConfigurationStoreCache"` key. You get a different cache instance.
- Passing `CancellationToken.None` everywhere instead of the `ct` you were given.
- License entitlement gaps that only show up in production. Use your production license key in your lower environments.
