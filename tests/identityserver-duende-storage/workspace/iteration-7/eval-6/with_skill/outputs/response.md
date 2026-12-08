# Adding a schema-validated `cost_center` integer to clients

Use a **data extension schema** for `SchemaId.Client`. Because the schema lives in code, register it with `AddInMemoryDataExtensionSchemas`. That way it is versioned with your app and identical on every node. **You don't need a SQL migration:** values are stored as generic attribute data, and only the schema definition changes.

## Define and register the schema

```csharp
// ClientSchemas.cs
using Duende.IdentityServer.DataExtensions;

public static class ClientSchemas
{
    public static readonly TypedAttributeDefinition<int> CostCenter =
        new(AttributeCode.Create("cost_center"), new ScalarAttributeType(ScalarDataType.Integer))
        {
            IsRequired = false,   // making it required later is a contract change
            IsQueryable = true    // only if you filter/sort on it (adds indexing cost)
        };

    public static readonly SchemaConfiguration Client = new()
    {
        SchemaId = SchemaId.Client,          // one schema per entity type
        AttributeDefinitions = [CostCenter]
    };
}
```

```csharp
// Program.cs
builder.Services.AddIdentityServer()
    .AddStorage(storage => storage.AddMsSql(...))
    .AddConfigurationStorage()      // registers IClientAdmin
    .AddOperationalStorage()
    .AddInMemoryDataExtensionSchemas([ClientSchemas.Client]);
```

(`AddInMemoryDataExtensionSchemas` stops having any effect once you use `AddDynamicSchemas()`. Use `AddDynamicSchemas()` only if admins must change schemas at runtime.)

## Create and update through `IClientAdmin`

```csharp
var ext = new AttributeValueCollection();
ext.Set(ClientSchemas.CostCenter, 4711);

var created = await clientAdmin.CreateAsync(new CreateClient
{
    ClientId = "billing-worker",
    AllowedGrantTypes = ["client_credentials"],
    AllowedScopes = ["billing.read"],
    ClientSecrets = [ new CreateClientSecret { PlaintextValue = secretFromVault } ],
    ExtendedProperties = ext
}, ct);
if (!created.IsSuccess) throw new InvalidOperationException(string.Join("; ", created.Errors));

// Update with optimistic concurrency
var current = await clientAdmin.GetByClientIdAsync("billing-worker", ct);
var update = current.Item.ToUpdate();
update.ExtendedProperties.Set(ClientSchemas.CostCenter, 4812);
var saved = await clientAdmin.UpdateAsync(current.Item.Id, update, current.Version, ct);
if (!saved.IsSuccess) throw new InvalidOperationException(string.Join("; ", saved.Errors)); // version conflict, validation_failed …
```

Validation: writing `"abc"`, an unknown attribute code, or (if required) leaving the value out returns `validation_failed`, and nothing is stored.

## Querying

```csharp
FilterBy<ClientFilter> filter = SearchExpression.Create("cost_center eq 4711");
var page = await clientAdmin.QueryAsync(new QueryRequest<ClientFilter, ClientSortField>
{
    Filter = filter,
    Sort = SortBy.Attribute(ClientSchemas.CostCenter.Code, SortDirection.Ascending),
    Range = DataRange.FromPage(1, 50)
}, ct);
```

## Reading it at runtime
In `IProfileService` or validators, the runtime `Client.Properties` is a flat string dictionary: `client.Properties["cost_center"]` gives `"4711"`.

Caveats: renaming, removing or retyping the attribute is a contract change. Values that no longer fit are dropped on read, and **saving the client then removes them permanently**. Make sure the code doesn't collide with built-in field names.
