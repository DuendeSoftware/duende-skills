# Spaces + EF Core stores + custom `ISigningKeyStore`: yes, two problems

## 1. EF Core stores don't work with Spaces

The EF Core configuration/operational stores (`AddConfigurationStore`/`AddOperationalStore`, or `AddEntityFrameworkConfigurationStore`/`AddEntityFrameworkOperationalStore` in 8.1) are **not space-aware**. Registering them together with `AddSpaces()` fails at startup with an `OptionsValidationException`. Spaces requires **Duende Storage** (`AddConfigurationStorage` / `AddOperationalStorage`, IdentityServer 8.1+), which partitions configuration and operational data per space and gives each space its own issuer.

So adopting Spaces means moving to Duende Storage. That's a planned data migration (export clients/resources/grants, import into Duende Storage) — there's no automated in-place upgrade tool. Operational data (grants, sessions) is often easier to let expire than to migrate.

```csharp
builder.Services.AddIdentityServer()
    .AddConfigurationStorage(/* Duende Storage options: SQL Server/PostgreSQL/... */)
    .AddOperationalStorage(/* ... */)
    .AddSpaces();
```

(See the Duende Storage and Spaces docs for exact options.)

## 2. Your custom `ISigningKeyStore` must partition keys per space

A custom signing key store is allowed with Spaces, but IdentityServer does **no startup validation** of it. If your store doesn't partition by space, every space loads and uses the same keys — keys leak across tenants, and one space's tokens validate against another's JWKS. You must:

- Resolve the current space in `LoadKeysAsync`, `StoreKeyAsync` and `DeleteKeyAsync` and scope all reads/writes to it (e.g. a `SpaceId` column / key prefix).
- Treat calls with no current space as the **Default** space.
- Keep the existing contract: return `SerializedKey` as stored, don't re-encrypt `Data` (it's protected by Data Protection when `DataProtected == true`).

```csharp
public sealed class SpaceAwareSigningKeyStore(KeyDb db, ICurrentSpace currentSpace) : ISigningKeyStore
{
    private string SpaceId => currentSpace.Id ?? "default";

    public async Task<IEnumerable<SerializedKey>> LoadKeysAsync(CancellationToken ct = default)
        => (await db.Keys.Where(k => k.SpaceId == SpaceId).ToListAsync(ct)).Select(k => k.ToSerializedKey());

    public async Task StoreKeyAsync(SerializedKey key, CancellationToken ct = default)
    {
        db.Keys.Add(KeyRow.From(key, SpaceId));
        await db.SaveChangesAsync(ct);
    }

    public Task DeleteKeyAsync(string id, CancellationToken ct = default)
        => db.Keys.Where(k => k.SpaceId == SpaceId && k.Id == id).ExecuteDeleteAsync(ct);
}

builder.Services.AddIdentityServer()
    // ... Duende Storage + AddSpaces()
    .AddSigningKeyStore<SpaceAwareSigningKeyStore>();
```

(`ICurrentSpace` is a placeholder for however you obtain the current space from the Spaces API.) Alternatively, drop the custom store and let Duende Storage's operational storage hold signing keys — it's already space-partitioned.

## Also
- Share ASP.NET Core Data Protection keys across nodes, or signing keys/grants can't be decrypted.
- Multi-Issuer alone only changes `iss`; it does not isolate data — Spaces does.
