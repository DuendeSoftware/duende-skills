# Fixing "No database provider has been configured for this DbContext"

This error means `ConfigureDbContext` was never set (or didn't call `UseSqlServer`), so EF has no provider. Separately, without `MigrationsAssembly`, `dotnet ef` will try to put migrations into `Duende.IdentityServer.EntityFramework` and fail. Configure both:

```csharp
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("IdentityServer")
    ?? throw new InvalidOperationException("Missing ConnectionStrings:IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    .AddConfigurationStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly));
        options.EnableTokenCleanup = true;
    });

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

## Migration commands

```bash
dotnet tool install --global dotnet-ef   # once

dotnet ef migrations add InitialIdentityServerConfigurationDbMigration \
  -c ConfigurationDbContext -o Data/Migrations/IdentityServer/ConfigurationDb

dotnet ef migrations add InitialIdentityServerPersistedGrantDbMigration \
  -c PersistedGrantDbContext -o Data/Migrations/IdentityServer/PersistedGrantDb

dotnet ef database update -c ConfigurationDbContext
dotnet ef database update -c PersistedGrantDbContext
```

Run these from the project folder (which references `Microsoft.EntityFrameworkCore.Design`). Use `-c` because there are two DbContexts.
