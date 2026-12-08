# Startup.cs → minimal hosting Program.cs (Duende IdentityServer)

Delete `Startup.cs`. Replace `Program.cs` with the code below. It keeps the same connection string and migrations assembly, and still migrates both databases at startup.

```csharp
using Duende.IdentityServer.EntityFramework.DbContexts;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var connectionString = @"server=(localdb)\mssqllocaldb;database=is_migration_sample;trusted_connection=yes";
var migrationsAssembly = typeof(Program).Assembly.FullName;

builder.Services.AddIdentityServer(options =>
    {
        // Required for production; read from a secret store, never commit it
        options.LicenseKey = builder.Configuration["IdentityServer:LicenseKey"];
        // Keep the issuer identical to IS4 if it was explicit / differs from the request URL
        // options.IssuerUri = "https://identity.example.com";
    })
    // AddDeveloperSigningCredential() removed: automatic key management is used instead
    .AddEntityFrameworkConfigurationStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    .AddEntityFrameworkOperationalStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(migrationsAssembly));
    });

builder.Services.AddControllersWithViews();

var app = builder.Build();

// Apply schema migrations (same behavior as the old Main)
using (var scope = app.Services.CreateScope())
{
    scope.ServiceProvider.GetRequiredService<PersistedGrantDbContext>().Database.Migrate();
    scope.ServiceProvider.GetRequiredService<ConfigurationDbContext>().Database.Migrate();
}

app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapDefaultControllerRoute();

app.Run();
```

## Notes
- **`typeof(Startup)` → `typeof(Program)`.** Both live in the same assembly, so the migrations assembly name doesn't change.
- **`AddConfigurationStore`/`AddOperationalStore` → `AddEntityFrameworkConfigurationStore`/`AddEntityFrameworkOperationalStore`.** The old names are obsolete in 8.1 and fail builds that treat warnings as errors. (On v7, the old names still apply.)
- **Namespaces:** `IdentityServer4.EntityFramework.DbContexts` → `Duende.IdentityServer.EntityFramework.DbContexts`. The unused `Mappers`/`Models` usings are gone, and implicit usings cover the rest.
- **Signing key:** `AddDeveloperSigningCredential` was removed. Automatic key management signs tokens in the Standard add-on and Advanced editions (legacy Business/Enterprise too). On Community or Lite, use `AddSigningCredential(...)`. If existing clients must keep validating tokens signed with the old `tempkey.jwk`, keep that key loaded during the transition.
- **Version:** the original `Main` ran the migrations but never called `Run()`. The new version migrates and then hosts the app. If you want a migrate-only tool, return after the migrate block.
- **csproj:** `net10.0`, `Duende.IdentityServer.EntityFramework` 8.1.*, and EF Core 10. Then run `dotnet ef migrations add UpdateToDuende_v8_1 -c PersistedGrantDbContext ...` and do the same for `ConfigurationDbContext`.
- **Data Protection:** add `builder.Services.AddDataProtection().PersistKeysToDbContext<...>().SetApplicationName("IdentityServer")` so keys stay valid across the .NET upgrade.
