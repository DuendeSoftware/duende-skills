## Signing Key Store

Docs: [signing key store reference (v8)](https://docs.duendesoftware.com/identityserver/reference/v8/stores/signing-key-store/), [key management](https://docs.duendesoftware.com/identityserver/fundamentals/key-management/).

Duende IdentityServer's automatic key management feature dynamically creates and rotates signing keys. Keys must be persisted across restarts and shared across nodes.

### Default: File System

The default `ISigningKeyStore` persists keys to the file system. This is suitable for single-node deployments only:

```csharp
// ✅ File system key store (default) — single node only
builder.Services.AddIdentityServer()
    .AddDeveloperSigningCredential(); // development only

// For production single-node: nothing extra needed; file system is the default
```

### EF Core Key Store

`AddOperationalStore()` automatically registers `ISigningKeyStore` against `PersistedGrantDbContext`:

```csharp
// ✅ EF-backed signing key store — required for multi-node deployments
builder.Services.AddIdentityServer()
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql =>
                sql.MigrationsAssembly(migrationsAssembly));
    });
// ISigningKeyStore is now backed by PersistedGrantDbContext
```

### Custom `ISigningKeyStore`

With Spaces, a custom `ISigningKeyStore` must keep keys per space itself (work without a space = Default space); no startup validation, so an unpartitioned store leaks keys across spaces.

```csharp
// ✅ Register a custom signing key store
builder.Services.AddIdentityServer()
    .AddSigningKeyStore<YourCustomSigningKeyStore>();
```

The `ISigningKeyStore` interface has three methods (CancellationToken parameters are v8+ only — see version note above):
- `LoadKeysAsync(CancellationToken ct)` — returns all `SerializedKey` records; called on startup and periodically
- `StoreKeyAsync(SerializedKey key, CancellationToken ct)` — persists a newly created key
- `DeleteKeyAsync(string id, CancellationToken ct)` — removes a retired key

### Data Protection Considerations

The `Data` property of `SerializedKey` may be encrypted via ASP.NET Core Data Protection (check `DataProtected == true`). When implementing a custom store:

- **Do not re-encrypt** data returned from `LoadKeysAsync` — IdentityServer decrypts it internally.
- **Ensure Data Protection keys are shared** across all nodes in a multi-node deployment. If node A encrypts a signing key and node B cannot decrypt it, token signing will fail.
- Store Data Protection keys in a shared location (Azure Blob, SQL, Redis) and protect them with a shared certificate or key vault key.

```csharp
// ✅ Share Data Protection keys across nodes (Azure Blob + Key Vault example)
builder.Services.AddDataProtection()
    .PersistKeysToAzureBlobStorage(/* blob container */)
    .ProtectKeysWithAzureKeyVault(/* key vault key id */);
```
