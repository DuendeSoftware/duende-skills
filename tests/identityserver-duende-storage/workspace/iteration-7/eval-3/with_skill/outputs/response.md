# Creating a scope, an API resource and a client_credentials client with Duende Storage

Prerequisite: IdentityServer 8.1 registered with `.AddStorage(...).AddConfigurationStorage()`. That call registers the admin services. These are .NET services, not HTTP endpoints, so put them behind your own authenticated, authorized and audited admin app.

```csharp
using Duende.IdentityServer.Admin;
using Duende.IdentityServer.Admin.ApiResources;
using Duende.IdentityServer.Admin.ApiScopes;
using Duende.IdentityServer.Admin.Clients;

public sealed class InventoryProvisioner(
    IApiScopeAdmin scopes,
    IApiResourceAdmin resources,
    IClientAdmin clients,
    ISecretSource vault)          // your own abstraction over Key Vault etc.
{
    public async Task ProvisionAsync(CancellationToken ct)
    {
        // 1. Scope first: resources and clients reference it.
        var scope = await scopes.CreateAsync(new CreateApiScope
        {
            Name = "inventory.read",
            DisplayName = "Read inventory"
        }, ct);
        ThrowIfFailed(scope);

        // 2. API resource that groups the scope (sets the aud claim).
        var resource = await resources.CreateAsync(new CreateApiResource
        {
            Name = "inventory-api",
            DisplayName = "Inventory API",
            Scopes = ["inventory.read"]
        }, ct);
        ThrowIfFailed(resource);

        // 3. Machine-to-machine client. Plaintext secret goes in and is hashed on write.
        var client = await clients.CreateAsync(new CreateClient
        {
            ClientId = "inventory-worker",
            ClientName = "Inventory worker",
            AllowedGrantTypes = ["client_credentials"],
            AllowedScopes = ["inventory.read"],
            ClientSecrets = [ new CreateClientSecret { PlaintextValue = await vault.GetAsync("inventory-worker", ct) } ]
        }, ct);
        ThrowIfFailed(client);
    }

    static void ThrowIfFailed<T>(SaveResult<T> r)
    {
        if (!r.IsSuccess)
            throw new InvalidOperationException(string.Join("; ", r.Errors)); // validation_failed, duplicate name, ...
    }
}
```

`CreateAsync` returns a `SaveResult<TId>` with typed IDs (`ApiScopeId`, `ApiResourceId`, `ClientId`), the new `Version` and any `Errors`.

## Safe concurrent updates (optimistic concurrency)

Every get returns a `Version`. `UpdateAsync` takes that version as the *expected* one. If another admin saved in the meantime, the update fails with a **version conflict** and nothing is overwritten. Re-read, re-apply and retry, or show the conflict to the user.

```csharp
public async Task RenameScopeAsync(IApiScopeAdmin scopes, string name, string newDisplayName, CancellationToken ct)
{
    for (var attempt = 0; attempt < 3; attempt++)
    {
        // Look up by name. QueryAsync filters can be "contains" matches, so GetByNameAsync is exact.
        var current = await scopes.GetByNameAsync(name, ct);
        if (!current.Found) throw new KeyNotFoundException(name);

        var update = current.Item.ToUpdate();         // full Update model
        update.DisplayName = newDisplayName;

        var result = await scopes.UpdateAsync(current.Item.Id, update, current.Version, ct);
        if (result.IsSuccess) return;                 // result.Version = new version

        if (!IsVersionConflict(result))
            throw new InvalidOperationException(string.Join("; ", result.Errors));
        // someone else saved first → loop: reload and re-apply
    }
    throw new InvalidOperationException("Scope was changed concurrently; please retry.");
}

static bool IsVersionConflict<T>(SaveResult<T> r) =>
    r.Errors.Any(e => e.Code.Contains("version", StringComparison.OrdinalIgnoreCase)
                   || e.Code.Contains("conflict", StringComparison.OrdinalIgnoreCase));
```

In an interactive admin UI, keep `current.Version` in the edit form (hidden field). When saving, pass it back to `UpdateAsync`. On a conflict, tell the admin "this scope was modified by someone else", reload the latest values and **don't** silently retry over their change.

Notes:
- `UpdateAsync` on a client can't change secrets. Rotate them with `CreateSecretAsync` followed by `DeleteSecretAsync`.
- Handle every error type: validation, duplicate name, not found and version conflict.
