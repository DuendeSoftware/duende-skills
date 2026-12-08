# Program.cs with minimal hosting

Replace `Startup.cs` and `Program.cs` with a single `Program.cs` (target `net8.0`, packages `Duende.IdentityServer.EntityFramework` 7.x and EF Core 8):

```csharp
using Duende.IdentityServer.EntityFramework.DbContexts;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var connectionString = @"server=(localdb)\mssqllocaldb;database=is_migration_sample;trusted_connection=yes";
var migrationsAssembly = typeof(Program).Assembly.FullName;

builder.Services.AddControllersWithViews();

builder.Services.AddIdentityServer(options =>
    {
        // options.LicenseKey = builder.Configuration["IdentityServer:LicenseKey"];
    })
    // Automatic key management replaces AddDeveloperSigningCredential;
    // keys are stored in the operational store (Keys table).
    .AddConfigurationStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(migrationsAssembly));
        options.EnableTokenCleanup = true;
    });

var app = builder.Build();

using (var scope = app.Services.CreateScope())
{
    scope.ServiceProvider.GetRequiredService<PersistedGrantDbContext>().Database.Migrate();
    scope.ServiceProvider.GetRequiredService<ConfigurationDbContext>().Database.Migrate();
}

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapDefaultControllerRoute();

app.Run();
```

Notes:
- `typeof(Startup)` becomes `typeof(Program)` for the migrations assembly.
- `UseIdentityServer()` still goes after `UseRouting()` (it also calls `UseAuthentication`).
- `UseEndpoints` is replaced by top-level `MapDefaultControllerRoute()`.
- The original Program only ran migrations and never called `Run()`. The version above migrates and then runs. Move the migrate step behind a flag/CLI arg if you prefer a separate step.
- Before running, add EF migrations for the schema changes from IS4 4.x to Duende 7:
  ```
  dotnet ef migrations add Duende_v7_Grants -c PersistedGrantDbContext -o Migrations/PersistedGrantDb
  dotnet ef migrations add Duende_v7_Config -c ConfigurationDbContext -o Migrations/ConfigurationDb
  ```
- If you need to keep the old developer key for existing tokens, keep `AddDeveloperSigningCredential()` temporarily (or load the `tempkey.jwk` as a validation key) and set `options.KeyManagement.Enabled` accordingly.
