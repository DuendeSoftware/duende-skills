# Making a custom `IClientStore` compile on IdentityServer v8

Two things change in the `IClientStore` contract in v8:

1. **Every async method takes a `CancellationToken`** as its last parameter. `FindClientByIdAsync(string)` becomes `FindClientByIdAsync(string clientId, CancellationToken ct)`.
2. **There is a new required method, `GetAllClientsAsync(CancellationToken ct)`**, which returns `IAsyncEnumerable<Client>`. IdentityServer uses it for Financial-Grade Security features and conformance reports. You don't call it often, but you have to implement it.

The project also has to target .NET 10 before any of this compiles.

## 1. Project file

Use the latest stable 8.x version from NuGet. At the time of writing that is 8.0.1.

```xml
<PropertyGroup>
  <TargetFramework>net10.0</TargetFramework>
  <Nullable>enable</Nullable>
  <ImplicitUsings>enable</ImplicitUsings>
</PropertyGroup>
<ItemGroup>
  <PackageReference Include="Duende.IdentityServer" Version="8.0.1" />
  <PackageReference Include="Duende.IdentityServer.EntityFramework" Version="8.0.1" />
  <PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" Version="10.0.0" />
</ItemGroup>
```

## 2. Updated `CustomClientStore`

```csharp
using System.Runtime.CompilerServices;

public class CustomClientStore : IClientStore
{
    private readonly AppDbContext _db;
    public CustomClientStore(AppDbContext db) => _db = db;

    // v8: CancellationToken added
    public async Task<Client?> FindClientByIdAsync(string clientId, CancellationToken ct)
    {
        return await _db.Clients.FirstOrDefaultAsync(c => c.ClientId == clientId, ct);
    }

    // v8: new required member
    public async IAsyncEnumerable<Client> GetAllClientsAsync(
        [EnumeratorCancellation] CancellationToken ct)
    {
        await foreach (var client in _db.Clients.AsNoTracking().AsAsyncEnumerable()
                           .WithCancellation(ct))
        {
            yield return client;
        }
    }
}
```

Notes on this code:
- Pass the `ct` you receive on to EF (`FirstOrDefaultAsync(..., ct)`). Don't substitute `CancellationToken.None`, or request cancellation stops working.
- `GetAllClientsAsync` has to return *all* clients. Streaming them with `IAsyncEnumerable` avoids loading them all into memory at once.
- `ICancellationTokenProvider` no longer exists in v8. If your store injected it, remove it and use the `ct` parameter instead.

## 3. Other compile errors in this same file

These will break the build alongside the client store:

- **`CustomClock : IClock`**: `IClock` is removed. Delete the class and inject the .NET `TimeProvider` (use `GetUtcNow()` where you used `UtcNow`). If you need a custom clock, register a `TimeProvider` subclass instead:
  ```csharp
  builder.Services.AddSingleton(TimeProvider.System);
  ```
- **`CustomClientCache : ICache<Client>`**: `ICache<T>` is removed. Use Microsoft `HybridCache`, injected as the keyed service `"ConfigurationStoreCache"` (`ServiceProviderKeys.ConfigurationStoreCache`), and remove the `AddTransient<ICache<Client>, ...>` registration.

## 4. Database migrations

Even though the question is about compiling, don't skip this. v8 adds SAML tables, and the operational store schema must match even if you don't use SAML:

```bash
dotnet ef migrations add Update_DuendeIdentityServer_v8_0_Saml -c PersistedGrantDbContext -o Migrations/PersistedGrantDb
dotnet ef database update -c PersistedGrantDbContext
```

If you also use the EF configuration store, add the matching `ConfigurationDbContext` migration.
