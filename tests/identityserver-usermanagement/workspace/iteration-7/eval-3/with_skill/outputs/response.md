# User Management on PostgreSQL

## Packages
```bash
dotnet add package Duende.Storage.PostgreSql
# IdentityServer 8.0 only: dotnet add package Duende.UserManagement.IdentityServer8 (8.1+ has it built in)
```

## Program.cs (8.1+)
```csharp
using Duende.IdentityServer.Models;
using Npgsql;

var builder = WebApplication.CreateBuilder(args);

// AddPostgreSql() resolves an NpgsqlDataSource singleton from DI
builder.Services.AddSingleton(_ =>
    NpgsqlDataSource.Create(builder.Configuration.GetConnectionString("UserManagement")!));

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
    options.UserInteraction.LoginUrl = "/Account/Login";
    options.UserInteraction.LogoutUrl = "/Account/Logout";
})
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    // Provider selection goes on the IdentityServer builder, not inside AddUserManagement
    .AddStorage(storage => storage.AddPostgreSql(/* o => o.SchemaName = "identity" */))
    .AddUserManagement(options =>
    {
        options.Authentication(auth => auth.UseSmtpOtpDispatcher(smtp =>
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

## Do I need migrations?

**Not EF Core migrations.** Duende Storage keeps documents in PostgreSQL (native JSONB), so there's no `dotnet ef migrations add`.

**The schema is not created automatically, though.** You must run the storage schema migration (`IStorageInstanceSchema.MigrateAsync`), or the tables won't exist and the first request fails.

Development (at startup):
```csharp
using (var scope = app.Services.CreateScope())
{
    var factory = scope.ServiceProvider.GetRequiredService<IStorageInstanceSchemaFactory>();
    var schema = await factory.GetStorageInstanceSchema(CancellationToken.None);
    await schema.MigrateAsync(CancellationToken.None);
}
```

Production:
- Run the migration **once, as a deployment step** (Duende CLI `storage migrate`, or a small migrator job/console app that calls `MigrateAsync`). Don't also migrate at startup in parallel.
- `MigrateAsync` is idempotent and takes advisory locks on PostgreSQL, so re-running it is safe.
- At app startup, check compatibility without changing anything:
```csharp
var check = await schema.CheckVersionAsync(ct);
if (!check.IsCompatible)
    throw new InvalidOperationException($"DB schema {check.CurrentVersion} != required {check.RequiredVersion}. Run migrations.");
```
- After upgrading packages (e.g. UM 1.0 → 8.1, schema V004 for case-insensitive unique attributes), run migrations again and re-index unique attributes.
- Give the migration account DDL rights. The runtime account only needs DML.

PostgreSQL is the recommended production store. SQLite is only for development and tests. On 8.0 the equivalent is `um.AddPostgreSqlStore()` inside `AddUserManagement`, migrated with `IDatabaseSchema.MigrateAsync`.
