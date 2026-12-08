# `NotSupportedException` from `IClientAdmin` with EF Core stores

That's expected. The configuration admin APIs (`IClientAdmin`, `IApiScopeAdmin`, `IApiResourceAdmin`, `IIdentityResourceAdmin`, `IIdentityProviderAdmin`, `ISamlServiceProviderAdmin`) are **only implemented by Duende Storage** (IdentityServer 8.1+). With EF Core (`AddConfigurationStore`) or in-memory stores, resolving them throws `NotSupportedException`.

You have two options:
1. **Stay on EF Core** (fully supported, not deprecated) and keep managing configuration through `ConfigurationDbContext` and its entities in your admin tool. Remember the EF secrets are hashes: hash with `"value".Sha256()` and add a `ClientSecret` row.
2. **Move configuration to Duende Storage** to get the supported admin APIs:
   ```csharp
   builder.Services.AddIdentityServer()
       .AddStorage(s => s.AddMsSql(...))      // or PostgreSql / Oracle
       .AddConfigurationStorage()             // registers stores + admin APIs
       .AddOperationalStorage();              // optional; operational can stay where it is during transition
   ```
   There's no in-place migration. Deploy the new schema (`duende storage migrate`), then export from EF and import through the admin APIs. **Secrets:** EF holds one-way hashes and the admin API needs plaintext, so re-provision from a vault or rotate.

The admin APIs are .NET services, not endpoints. Your admin tool must add its own authentication, authorization and auditing.

## Rotating a client secret (Duende Storage)

`UpdateAsync` **can't** change secrets. Use the dedicated secret methods, adding the new secret before removing the old one so there's no downtime:

```csharp
var client = await clientAdmin.GetByClientIdAsync("inventory-worker", ct);
if (!client.Found) throw new KeyNotFoundException();

// 1. add the new secret (plaintext in, hashed on write, never returned)
var added = await clientAdmin.CreateSecretAsync(client.Item.Id, new CreateClientSecret
{
    PlaintextValue = newSecretFromVault,
    Description = "rotated 2026-12",
    Expiration = DateTime.UtcNow.AddMonths(6)
}, ct);
if (!added.IsSuccess) throw new InvalidOperationException(string.Join("; ", added.Errors)); // e.g. validation_failed

// 2. roll out the new secret to the client app, wait until it's in use
// 3. delete the old one
var deleted = await clientAdmin.DeleteSecretAsync(client.Item.Id, oldSecretId, ct);
if (!deleted.IsSuccess) throw new InvalidOperationException(string.Join("; ", deleted.Errors));
```

Secret changes run `IClientConfigurationValidator`, so an invalid client configuration gives `validation_failed`.

## Updating an API scope (optimistic concurrency)

```csharp
var current = await apiScopeAdmin.GetByNameAsync("inventory.read", ct);
if (!current.Found) throw new KeyNotFoundException();

var update = current.Item.ToUpdate();
update.DisplayName = "Read inventory data";
update.UserClaims = ["department"];

var result = await apiScopeAdmin.UpdateAsync(current.Item.Id, update, current.Version, ct);
if (!result.IsSuccess)
{
    // version conflict → someone else changed it; reload and retry / tell the admin
    // also: validation errors, duplicate name, not found
    throw new InvalidOperationException(string.Join("; ", result.Errors));
}
```

Use `GetByNameAsync` for exact lookups. `QueryAsync` filters can be *contains* matches.
