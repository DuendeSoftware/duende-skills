# EF Core stores with separate schemas (SQL Server)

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
        options.DefaultSchema = "idscfg";
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString, sql =>
        {
            sql.MigrationsAssembly(migrationsAssembly);
            sql.MigrationsHistoryTable("__EFMigrationsHistory", "idscfg");
        });
    })
    .AddOperationalStore(options =>
    {
        options.DefaultSchema = "idsop";
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString, sql =>
        {
            sql.MigrationsAssembly(migrationsAssembly);
            sql.MigrationsHistoryTable("__EFMigrationsHistory", "idsop");
        });
        options.EnableTokenCleanup = true;
    });

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

`DefaultSchema` puts all the store tables into that schema. `MigrationsHistoryTable` gives each context its own history table, so the two contexts' migrations, which share one database, don't get mixed up.

## Migrations (generate after setting the schemas)

```bash
dotnet ef migrations add InitialConfiguration -c ConfigurationDbContext -o Data/Migrations/Configuration
dotnet ef migrations add InitialPersistedGrant -c PersistedGrantDbContext -o Data/Migrations/PersistedGrant
dotnet ef database update -c ConfigurationDbContext
dotnet ef database update -c PersistedGrantDbContext
```

The migrations create the `idscfg` and `idsop` schemas (`EnsureSchema`). If you change a schema later, you need new migrations.
