# Development-only database initialisation and seeding

```csharp
using Duende.IdentityServer.EntityFramework.DbContexts;
using Duende.IdentityServer.EntityFramework.Mappers;
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var cs = builder.Configuration.GetConnectionString("IdentityServer")!;
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    .AddConfigurationStore(o =>
        o.ConfigureDbContext = b => b.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly)))
    .AddOperationalStore(o =>
        o.ConfigureDbContext = b => b.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly)));

var app = builder.Build();

if (app.Environment.IsDevelopment())
{
    await DatabaseInitializer.InitializeAsync(app);
}

app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();

public static class DatabaseInitializer
{
    public static async Task InitializeAsync(WebApplication app)
    {
        using var scope = app.Services.CreateScope();
        var sp = scope.ServiceProvider;

        await sp.GetRequiredService<PersistedGrantDbContext>().Database.MigrateAsync();

        var context = sp.GetRequiredService<ConfigurationDbContext>();
        await context.Database.MigrateAsync();

        if (!await context.Clients.AnyAsync())
        {
            foreach (var client in Config.Clients)
                context.Clients.Add(client.ToEntity());
        }

        if (!await context.ApiScopes.AnyAsync())
        {
            foreach (var scopeDef in Config.ApiScopes)
                context.ApiScopes.Add(scopeDef.ToEntity());
        }

        if (!await context.IdentityResources.AnyAsync())
        {
            foreach (var resource in Config.IdentityResources)
                context.IdentityResources.Add(resource.ToEntity());
        }

        await context.SaveChangesAsync();
    }
}

// Config class unchanged...
```

Notes:
- `ToEntity()` comes from `Duende.IdentityServer.EntityFramework.Mappers` and maps the models to EF entities.
- Create the migrations first:
  ```bash
  dotnet ef migrations add InitialConfiguration -c ConfigurationDbContext -o Data/Migrations/Configuration
  dotnet ef migrations add InitialPersistedGrant -c PersistedGrantDbContext -o Data/Migrations/PersistedGrant
  ```
- The `IsDevelopment()` guard matters. In production, apply migrations through your deployment pipeline (for example, `dotnet ef migrations script` or a migration bundle), not on app startup. Startup migrations race when several instances start at once.
