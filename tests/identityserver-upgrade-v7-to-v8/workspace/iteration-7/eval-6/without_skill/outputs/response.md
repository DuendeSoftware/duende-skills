# IResourceStore: IEnumerable<T> to IReadOnlyCollection<T>

v8 changes store return types from `IEnumerable<T>` to `IReadOnlyCollection<T>`. This avoids repeated enumeration and deferred-query surprises. Methods also gain a `CancellationToken`. Update your implementation to match:

```csharp
public class CustomResourceStore : IResourceStore
{
    private readonly AppDbContext _db;
    public CustomResourceStore(AppDbContext db) => _db = db;

    public async Task<IReadOnlyCollection<IdentityResource>> FindIdentityResourcesByScopeNameAsync(
        IEnumerable<string> scopeNames, CancellationToken ct)
        => await _db.IdentityResources.Where(x => scopeNames.Contains(x.Name)).ToListAsync(ct);

    public async Task<IReadOnlyCollection<ApiScope>> FindApiScopesByNameAsync(
        IEnumerable<string> scopeNames, CancellationToken ct)
        => await _db.ApiScopes.Where(x => scopeNames.Contains(x.Name)).ToListAsync(ct);

    public async Task<IReadOnlyCollection<ApiResource>> FindApiResourcesByScopeNameAsync(
        IEnumerable<string> scopeNames, CancellationToken ct)
        => await _db.ApiResources.Where(x => x.Scopes.Any(s => scopeNames.Contains(s))).ToListAsync(ct);

    public async Task<IReadOnlyCollection<ApiResource>> FindApiResourcesByNameAsync(
        IEnumerable<string> names, CancellationToken ct)
        => await _db.ApiResources.Where(x => names.Contains(x.Name)).ToListAsync(ct);

    public async Task<Resources> GetAllResourcesAsync(CancellationToken ct) => new(
        await _db.IdentityResources.ToListAsync(ct),
        await _db.ApiResources.ToListAsync(ct),
        await _db.ApiScopes.ToListAsync(ct));
}
```

Tips:
- Materialise results with `.ToList()`, `.ToArray()` or `ToListAsync()`. `List<T>` and arrays already implement `IReadOnlyCollection<T>`. Return `[]` or `Array.Empty<T>()` instead of `Enumerable.Empty<T>()`.
- If you implemented the methods with `yield return`, rewrite them to build a list.
- Callers that consumed `IEnumerable<T>` keep compiling. Code that assigned the result to `List<T>` needs a change.
- Check the parameter types against the v8 interface; let the IDE's "implement interface" generate the exact signatures.
- Apply the same change to other custom stores that return collections, such as `IPersistedGrantStore.GetAllAsync` and `ISigningKeyStore.LoadKeysAsync`.
