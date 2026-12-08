# Extending the user profile schema

## 1. Static (code) approach
Define the schema at startup, keeping built-ins and adding `department`:
```csharp
builder.Services.AddIdentityServer()
    .AddUserManagement(um =>
    {
        um.UserProfile.Attributes.Add(new UserAttributeDefinition
        {
            Name = "department",
            DisplayName = "Department",
            Type = UserAttributeType.String,
            Required = false,
            ClaimType = "department"
        });
        // email, name etc. remain from the default schema — don't clear it
    })
    .AddSqliteStore("Data Source=users.db");
```
Expose it in tokens:
```csharp
new IdentityResource("org", ["department"])
```
and allow the `org` scope on the client.

## 2. Runtime-editable schema
Store schema definitions in the database and let admins manage them through an admin API/UI:
```csharp
builder.Services.AddIdentityServer()
    .AddUserManagement(um => um.UserProfile.UseStoredSchema = true)
    .AddSqliteStore("Data Source=users.db");

app.MapPost("/admin/schema/attributes", async (UserAttributeDefinition def, IUserSchemaStore store) =>
{
    await store.AddAttributeAsync(def);
    return Results.Created($"/admin/schema/attributes/{def.Name}", def);
}).RequireAuthorization("admin");
```
Seed the DB once with the built-in attributes plus `department`.

## Caveats
- Protect admin endpoints with a strict policy.
- Removing/renaming attributes affects existing data and claim mappings; prefer deprecating.
- Cache the schema and invalidate on change.
