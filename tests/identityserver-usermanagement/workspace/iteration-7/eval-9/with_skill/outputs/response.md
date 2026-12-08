# Adding a `department` attribute, statically and at runtime

`AddUserManagement()` registers `BuiltInSchemas.UserProfile`: `email` (required, unique), `name`, `given_name`, `family_name`.

## Approach 1: extend the built-in schema in code

`Extend` keeps every built-in attribute and adds yours. It throws `InvalidOperationException` if a code already exists.

```csharp
var department = new AttributeDefinition
{
    Code = AttributeCode.Create("department"),
    AttributeType = new ScalarAttributeType(ScalarDataType.String),   // Casing defaults to Insensitive
    Description = AttributeDescription.Create("The department the user belongs to.")
};

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
    options.UserInteraction.LoginUrl = "/Account/Login";
    options.UserInteraction.LogoutUrl = "/Account/Logout";
})
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddStorage(s => s.AddSqlite(o => o.ConnectionString = "Data Source=users.db"))
    .AddUserManagement(_ => { })
    .AddInMemoryDataExtensionSchemas([BuiltInSchemas.UserProfile.Extend(department)]);
```

- Same `SchemaId.UserProfile`, so it overrides the built-in schema. Registration order relative to `AddUserManagement` doesn't matter, and the last one registered wins.
- `BuiltInSchemas.UserProfile` returns a fresh mutable instance on each access.
- You can also pass `OidcStandardAttributes.*` (e.g. `Nickname`), or `AttributeGroup`s through `Extend(attributes, groups)`, setting `GroupCode`/`Order`.
- Don't build a *replacement* `SchemaConfiguration` unless you mean to. A replacement drops `email`/`name` unless you add them back.

Setting it:
```csharp
var update = profile.ToUpdate();
update.Set(AttributeCode.Create("department"), "Engineering");
await selfService.TryUpdateAsync(subjectId, update.Validate(), ct);
```
To issue it as a claim, add `"department"` to an identity resource's `UserClaims`.

## Approach 2: admins edit the schema at runtime

```csharp
builder.Services.AddIdentityServer()
    .AddStorage(s => s.AddPostgreSql())
    .AddUserManagement(_ => { })
    .AddDynamicSchemas();   // schemas live in storage, managed through ISchemaAdmin
```

**Important:** in dynamic mode, in-memory schemas, **including the built-in profile**, are neither used nor seeded. `GetAsync(SchemaId.UserProfile)` returns not-found until you create the schema. Seed it once, with email/name included:

```csharp
public class ProfileSchemaSeeder(IServiceProvider root) : IHostedService
{
    public async Task StartAsync(CancellationToken ct)
    {
        using var scope = root.CreateScope();
        var admin = scope.ServiceProvider.GetRequiredService<ISchemaAdmin>();
        var existing = await admin.GetAsync(SchemaId.UserProfile, ct);
        if (existing is null /* not found */)
        {
            var schema = BuiltInSchemas.UserProfile.Extend(new AttributeDefinition
            {
                Code = AttributeCode.Create("department"),
                AttributeType = new ScalarAttributeType(ScalarDataType.String),
                Description = AttributeDescription.Create("The department the user belongs to.")
            });
            await admin.CreateAsync(schema, ct);
        }
    }
    public Task StopAsync(CancellationToken ct) => Task.CompletedTask;
}
```

Admin edit (get → modify → update with the version for optimistic concurrency):
```csharp
var current = await schemaAdmin.GetAsync(SchemaId.UserProfile, ct);
var config = current.Schema;                 // mutable copy
config.AttributeDefinitions.Add(new AttributeDefinition
{
    Code = AttributeCode.Create("cost_center"),
    AttributeType = new ScalarAttributeType(ScalarDataType.String),
    Description = AttributeDescription.Create("Cost center")
});
var result = await schemaAdmin.UpdateAsync(config, current.Version, ct);
// On a version conflict, reload and retry, or show the conflict to the admin
```
(Exact result/record member names follow the `ISchemaAdmin` API in your version. `IUserProfileSchemaAdmin` has been removed.)

### Things to know
- Removing an attribute doesn't purge stored values. Validation happens on write. In 8.1, stored values that don't match the schema are left out on read.
- There's no reorder API. Change `Order`/`GroupCode` and update the whole schema.
- Changing uniqueness or casing on existing data can cause collisions (Insensitive: `Alice` == `alice`).
- Keep `email` required and unique if users sign in with email OTP.
- Protect the admin endpoint/UI with a strict authorization policy.
