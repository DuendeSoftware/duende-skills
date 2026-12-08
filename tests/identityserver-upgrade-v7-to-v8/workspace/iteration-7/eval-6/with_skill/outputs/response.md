# Fixing `IEnumerable<T>` → `IReadOnlyCollection<T>` in a custom `IResourceStore`

In v8, nine interfaces changed their return types from `Task<IEnumerable<T>>` to **`Task<IReadOnlyCollection<T>>`**, and **every async method also takes a `CancellationToken`**. Input parameters (`IEnumerable<string> scopeNames`) stay the same. For `IResourceStore`, that means:

```csharp
public class CustomResourceStore : IResourceStore
{
    private readonly AppDbContext _db;
    public CustomResourceStore(AppDbContext db) => _db = db;

    public async Task<IReadOnlyCollection<IdentityResource>> FindIdentityResourcesByScopeNameAsync(
        IEnumerable<string> scopeNames, CancellationToken ct)
    {
        var names = scopeNames.ToArray();
        return await _db.IdentityResources.Where(x => names.Contains(x.Name)).ToListAsync(ct);
    }

    public async Task<IReadOnlyCollection<ApiScope>> FindApiScopesByNameAsync(
        IEnumerable<string> scopeNames, CancellationToken ct)
    {
        var names = scopeNames.ToArray();
        return await _db.ApiScopes.Where(x => names.Contains(x.Name)).ToListAsync(ct);
    }

    public async Task<IReadOnlyCollection<ApiResource>> FindApiResourcesByScopeNameAsync(
        IEnumerable<string> scopeNames, CancellationToken ct)
    {
        var names = scopeNames.ToArray();
        return await _db.ApiResources
            .Where(r => r.Scopes.Any(s => names.Contains(s)))
            .ToListAsync(ct);
    }

    public async Task<IReadOnlyCollection<ApiResource>> FindApiResourcesByNameAsync(
        IEnumerable<string> apiResourceNames, CancellationToken ct)
    {
        var names = apiResourceNames.ToArray();
        return await _db.ApiResources.Where(x => names.Contains(x.Name)).ToListAsync(ct);
    }

    public async Task<Resources> GetAllResourcesAsync(CancellationToken ct) =>
        new(await _db.IdentityResources.ToListAsync(ct),
            await _db.ApiResources.ToListAsync(ct),
            await _db.ApiScopes.ToListAsync(ct));
}
```

## How to fix the compile errors

- `List<T>` and `T[]` both implement `IReadOnlyCollection<T>`. `ToListAsync(ct)` / `ToArray()` fixes most errors.
- If a method used to return a lazy `IEnumerable` (a `yield`, a `Where(...)` without materializing), materialize it now:
  ```csharp
  return Task.FromResult<IReadOnlyCollection<ApiScope>>(_scopes.Where(...).ToList());
  ```
- In-memory empty results: `Task.FromResult<IReadOnlyCollection<ApiScope>>(Array.Empty<ApiScope>())`, or `[]`.
- Code that *calls* these methods now gets `IReadOnlyCollection<T>`. You can use `.Count` instead of `.Count()`.
- Pass the `ct` through to EF. Don't use `CancellationToken.None`.

The same `IReadOnlyCollection` change affects other store and service interfaces too (for example `IPersistedGrantStore.GetAllAsync` and the related validators and stores). Fix them with the same pattern.

## Elsewhere in your `Program.cs`

The other v8 changes will break the build at the same time: `IClientStore` needs a `ct` and the new `GetAllClientsAsync` (`IAsyncEnumerable<Client>`), `IClock` is replaced by `TimeProvider`, and `ICache<Client>` is replaced by a keyed `HybridCache` (`"ConfigurationStoreCache"`).
