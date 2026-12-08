# User Management with PostgreSQL

## Package
```xml
<PackageReference Include="Duende.UserManagement.Storage.PostgreSql" Version="1.*" />
```

## Program.cs
```csharp
builder.Services.AddIdentityServer(o => o.EmitStaticAudienceClaim = true)
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddUserManagement()
    .AddPostgreSqlStore(builder.Configuration.GetConnectionString("UserManagement")!);
```
```json
"ConnectionStrings": { "UserManagement": "Host=db;Database=identity_users;Username=idsrv;Password=..." }
```

## Migrations
Yes, the schema must exist. Options:
- Let the app apply migrations at startup (convenient for dev; risky with multiple instances racing).
- For production, run migrations as a separate deployment step (a migration job/init container or a generated SQL script reviewed by a DBA), with the app account having only DML permissions.

If the store is EF Core based:
```bash
dotnet ef migrations script --idempotent -o usermanagement.sql
```
and apply it in your pipeline. Re-run on every upgrade of the User Management package since new versions may change the schema.
