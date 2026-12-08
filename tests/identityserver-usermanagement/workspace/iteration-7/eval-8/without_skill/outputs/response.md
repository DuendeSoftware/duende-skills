# User Management in a separate PostgreSQL database

Keep your existing Duende Storage registrations for configuration/operational data, and point User Management's store at its own connection string.

```csharp
var cfg = builder.Configuration;

builder.Services.AddIdentityServer(o => o.EmitStaticAudienceClaim = true)
    .AddStorage(s => s.UseNpgsql(cfg.GetConnectionString("IdentityServer")))
    .AddConfigurationStorage()
    .AddOperationalStorage()
    .AddUserManagement()
    .AddPostgreSqlStore(cfg.GetConnectionString("UserManagement")!);
```
```json
"ConnectionStrings": {
  "IdentityServer": "Host=db1;Database=idsrv;Username=idsrv;Password=...",
  "UserManagement": "Host=db2;Database=idsrv_users;Username=um;Password=..."
}
```

## Migrations
- Each store has its own schema/migration history; migrate them independently.
- Run migrations as a deployment step (CI job / init container) rather than at app start to avoid races across instances:
```bash
dotnet ef migrations script --idempotent --context UserManagementDbContext -o um.sql
psql "$UM_CONN" -f um.sql
```
- Use separate DB users per database; the app account needs only DML rights.

## Considerations
- No cross-database transactions: subject IDs link users to grants, so deleting a user should also clean up persisted grants/sessions in the IdentityServer DB.
- Size connection pools separately; tune the user DB for write load (indexes on email/username).
- Back up both databases consistently.
