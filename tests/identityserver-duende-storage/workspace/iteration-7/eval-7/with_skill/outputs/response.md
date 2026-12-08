# Why SAML IdP creation fails after switching to `AddDynamicSchemas()`

`AddSamlDynamicProvider()` registers the `idp:saml` schema (`SchemaId.SamlIdentityProvider`) as an **in-memory** built-in schema. Once you call `AddDynamicSchemas()`, the **database becomes the only schema source**:

- in-memory schemas (from `AddInMemoryDataExtensionSchemas` *and* the built-ins registered by `AddSamlDynamicProvider()` / `AddOidcDynamicProvider()`) are **no longer used**, and
- they are **not seeded** into the database automatically.

So there is no `idp:saml` schema in the store. Every `ExtendedProperties` value you send looks like an unknown attribute, and the admin API rejects it with `validation_failed`.

## Fix: create the built-in schema in the schema store once

Keep `AddSamlDynamicProvider()`: you still need it for the runtime handler. Then provision `BuiltInSchemas.SamlProvider` through `ISchemaAdmin`, ideally from a single deployment or provisioning process to avoid races. A startup hosted service also works if you guard it:

```csharp
using Duende.IdentityServer.DataExtensions;              // formerly Duende.Storage.EntityAttributeValue
using Duende.IdentityServer.Stores.Storage.IdentityProviders;

public sealed class SamlSchemaProvisioner(IServiceProvider services) : IHostedService
{
    public async Task StartAsync(CancellationToken ct)
    {
        using var scope = services.CreateScope();
        var schemaAdmin = scope.ServiceProvider.GetRequiredService<ISchemaAdmin>();

        var existing = await schemaAdmin.GetAsync(SchemaId.SamlIdentityProvider, ct); // "idp:saml"
        if (existing.Found) return;

        var result = await schemaAdmin.CreateAsync(BuiltInSchemas.SamlProvider, ct);
        if (!result.IsSuccess)
            throw new InvalidOperationException(
                "Failed to create idp:saml schema: " + string.Join("; ", result.Errors));
    }

    public Task StopAsync(CancellationToken ct) => Task.CompletedTask;
}
```

```csharp
builder.Services.AddIdentityServer()
    .AddStorage(s => s.AddMsSql(...))
    .AddConfigurationStorage()
    .AddOperationalStorage()
    .AddDynamicSchemas()          // ISchemaStore + ISchemaAdmin, DB-backed
    .AddSamlDynamicProvider();    // still required (runtime + IdP type)

builder.Services.AddHostedService<SamlSchemaProvisioner>();
```

Do the same for `BuiltInSchemas.OidcProvider` (`idp:oidc`) if you create OIDC IdPs, and for any client or resource schemas you used to register in memory.

If you also want custom SAML attributes, create `BuiltInSchemas.SamlProvider.Extend(myAttr)` instead. Later changes follow get → modify → `ISchemaAdmin.UpdateAsync(schemaId, schema, version, ct)`. A full replacement schema with the same ID drops the built-in attributes unless you include them.

If admins don't actually need to edit schemas at runtime, the simpler option is to remove `AddDynamicSchemas()` and keep the in-memory schemas.
