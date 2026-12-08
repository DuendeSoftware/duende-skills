# Why `AddSqliteStore(...)` inside `AddUserManagement` doesn't create the database

There are two separate problems:

1. **Wrong place / wrong API (8.1+).** In IdentityServer 8.1 the storage provider is chosen with `AddStorage(...)` **on the IdentityServer builder**, not inside the `AddUserManagement` lambda. `AddUserManagement` only maps the `user-management` data category to a storage instance. `AddSqliteStore` is the 8.0 API.
2. **The schema is never auto-created.** Duende Storage is document-based (no EF migrations), but it doesn't create tables on its own. You must call `MigrateAsync()`. Nothing creates the database file or tables until you do, so the first query fails.

## Fixed Program.cs (8.1+)
```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
    options.UserInteraction.LoginUrl = "/Account/Login";
    options.UserInteraction.LogoutUrl = "/Account/Logout";
})
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddStorage(storage => storage.AddSqlite(o => o.ConnectionString = "Data Source=users.db"))   // here
    .AddUserManagement(options =>
    {
        // only UM options here (authentication/OTP etc.), no storage
        options.Authentication(auth => auth.UseSmtpOtpDispatcher(smtp =>
            builder.Configuration.GetSection("Smtp").Bind(smtp)));
    });

builder.Services.AddRazorPages();

var app = builder.Build();

// Create/upgrade the schema before handling requests
using (var scope = app.Services.CreateScope())
{
    var factory = scope.ServiceProvider.GetRequiredService<IStorageInstanceSchemaFactory>();
    var schema = await factory.GetStorageInstanceSchema(CancellationToken.None);
    await schema.MigrateAsync(CancellationToken.None);
}

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapRazorPages();
app.Run();
```

Packages: `Duende.Storage.Sqlite`. On 8.1 User Management comes with `Duende.IdentityServer`. Make sure you target **.NET 10**.

## If you're on 8.0
There, `um.AddSqliteStore(...)` inside `AddUserManagement` *is* correct. You were still missing the migration:
```csharp
using var scope = app.Services.CreateScope();
await scope.ServiceProvider.GetRequiredService<IDatabaseSchema>().MigrateAsync(CancellationToken.None);
```

## Other things to check
- Don't register the provider twice. If you already call `AddStorage(...)` for IdentityServer config/operational data, User Management shares that instance. Adding another provider for the same instance throws `InvalidOperationException`.
- `AddSqliteInMemory()` is for tests only. Data disappears when the app stops.
- Use `UseIdentityServer()`, not `UseAuthentication()`.
- SQLite is for development. In production use PostgreSQL, SQL Server or Oracle, and migrate as a deployment step.
