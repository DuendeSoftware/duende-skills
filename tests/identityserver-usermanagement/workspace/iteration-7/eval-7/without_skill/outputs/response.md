# Why `AddSqliteStore` inside the lambda doesn't work

The lambda passed to `AddUserManagement(options => ...)` configures **options**; it's run lazily (when options are resolved), not during service registration. Registering a store inside it either doesn't compile on the options type, or registers nothing in time — so no store services exist and the DB is never created.

Register the store on the builder returned by `AddUserManagement`:

```csharp
builder.Services.AddIdentityServer(o => o.EmitStaticAudienceClaim = true)
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddUserManagement(options =>
    {
        // only option settings here
    })
    .AddSqliteStore(builder.Configuration.GetConnectionString("UserManagement")!);
```
```json
"ConnectionStrings": { "UserManagement": "Data Source=usermanagement.db" }
```

Also check:
- The schema still needs creating: enable/run the store's migration (or startup initialization) before handling requests.
- The SQLite file path is writable by the process (relative paths resolve against the content root/working dir).
- The `Duende.UserManagement` SQLite storage package is referenced.
