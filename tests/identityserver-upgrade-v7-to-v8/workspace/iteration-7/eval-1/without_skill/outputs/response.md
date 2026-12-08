# Updating a custom IClientStore for IdentityServer v8

v8 changes store interfaces in two ways: they take a `CancellationToken`, and they return read-only collections. For `IClientStore`, the method signature now takes a cancellation token:

```csharp
public class CustomClientStore : IClientStore
{
    private readonly AppDbContext _db;
    public CustomClientStore(AppDbContext db) => _db = db;

    public async Task<Client?> FindClientByIdAsync(string clientId, CancellationToken ct)
    {
        return await _db.Clients.FirstOrDefaultAsync(c => c.ClientId == clientId, ct);
    }
}
```

Pass `ct` through to EF Core and to any other async calls.

Steps:
1. Update the packages to 8.0.x (`Duende.IdentityServer`, `Duende.IdentityServer.EntityFramework`). v8 may require a newer target framework; check the release notes and move to `net10.0` if it is required.
2. Add the `CancellationToken` parameter as shown above.
3. Leave the DI registration as is (`AddTransient<IClientStore, CustomClientStore>()`), or use `.AddClientStore<CustomClientStore>()` together with `.AddClientStoreCache<>()` if you want caching.
4. Remove `AddInMemoryClients` if your custom store should be the source of clients. Otherwise registration order decides which store wins.
5. The same `Program.cs` uses `IClock` and `ICache<Client>`. These have changed too: use `TimeProvider` instead of `IClock`, and the new caching approach instead of `ICache<T>`. Fix them in the same pass.
