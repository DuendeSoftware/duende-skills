# User Management in a dedicated PostgreSQL database

By default, `AddUserManagement()` uses the **default** storage instance, the one your `AddStorage(...)` already set up for configuration and operational data. To isolate it, create a **named storage instance** with its own provider and connection, and map User Management to it.

## Program.cs
```csharp
using Duende.IdentityServer.Models;
using Npgsql;

var builder = WebApplication.CreateBuilder(args);

var umInstance = StorageInstanceId.Create("user-management");

// Default instance (IdentityServer config + operational)
builder.Services.AddSingleton(_ =>
    NpgsqlDataSource.Create(builder.Configuration.GetConnectionString("IdentityServer")!));
// Separate database for User Management, as a keyed data source
builder.Services.AddKeyedSingleton(umInstance.Value, (_, _) =>
    NpgsqlDataSource.Create(builder.Configuration.GetConnectionString("UserManagement")!));

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
    options.UserInteraction.LoginUrl = "/Account/Login";
    options.UserInteraction.LogoutUrl = "/Account/Logout";
})
    .AddStorage(storage => storage.AddPostgreSql())          // default instance
    .AddConfigurationStorage()
    .AddOperationalStorage()
    .AddStorage(umInstance, storage => storage.AddPostgreSql(
        sp => sp.GetRequiredKeyedService<NpgsqlDataSource>(umInstance.Value)))
    .AddUserManagement(umInstance, um =>
    {
        um.Authentication(auth => auth.UseSmtpOtpDispatcher(smtp =>
            builder.Configuration.GetSection("Smtp").Bind(smtp)));
    });

builder.Services.AddRazorPages();
var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapRazorPages();
app.Run();
```

```json
"ConnectionStrings": {
  "IdentityServer": "Host=db1;Database=identityserver;Username=...;Password=...",
  "UserManagement": "Host=db2;Database=usermanagement;Username=...;Password=..."
}
```

Don't call `AddStorage(...)` a second time for the **default** instance. Selecting a second provider for the same instance throws `InvalidOperationException`. The named instance is what lets you register a second provider.

## Migrating
Each instance has its own schema and must be migrated **explicitly**. Migrating the default instance doesn't touch the User Management database.

```csharp
using (var scope = app.Services.CreateScope())
{
    var factory = scope.ServiceProvider.GetRequiredService<IStorageInstanceSchemaFactory>();

    var isSchema = await factory.GetStorageInstanceSchema(CancellationToken.None);              // default
    await isSchema.MigrateAsync(CancellationToken.None);

    var umSchema = await factory.GetStorageInstanceSchema(umInstance, CancellationToken.None);  // UM database
    await umSchema.MigrateAsync(CancellationToken.None);
}
```

- That startup code is a development convenience. In production run migrations for **both** instances as a single deployment step (Duende CLI `storage migrate` per instance, or a migrator job), not alongside app startup.
- `MigrateAsync` is idempotent (advisory locks on PostgreSQL). At startup you can call `CheckVersionAsync` on each instance and fail fast if `!IsCompatible`.
- No EF Core migrations are involved. It's document storage (JSONB).

## Moving existing users
If User Management data already lives in the shared database, the new database starts empty. Export and re-import the users (`IUserImporter`, preserving subject IDs) before switching.

## Notes
- If you use Spaces, User Management data goes to the resolved space's pool by default. Make sure the pool mapping and this instance agree.
- You can tune the pool size and connection limits of the UM `NpgsqlDataSource` on its own.
