# Development-only database initialization (migrate + seed)

```csharp
using Duende.IdentityServer.EntityFramework.DbContexts;
using Duende.IdentityServer.EntityFramework.Mappers;
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    .AddConfigurationStore(options =>
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly)))
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly));
        options.EnableTokenCleanup = true;
    });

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
    // Development only. In production, run migrations from the deploy pipeline,
    // not at startup (multi-instance startups race on Migrate()).
    public static async Task InitializeAsync(WebApplication app)
    {
        await using var scope = app.Services.CreateAsyncScope();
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
```

Prerequisites: create the migrations first:

```shell
dotnet ef migrations add InitialIdentityServerConfigurationDb -c ConfigurationDbContext -o Data/Migrations/IdentityServer/ConfigurationDb
dotnet ef migrations add InitialIdentityServerOperationalDb -c PersistedGrantDbContext -o Data/Migrations/IdentityServer/OperationalDb
```

`ToEntity()` comes from `Duende.IdentityServer.EntityFramework.Mappers` and converts the model to the EF entity (secrets stay hashed). Each table is seeded independently and only when empty, so restarts are idempotent.
