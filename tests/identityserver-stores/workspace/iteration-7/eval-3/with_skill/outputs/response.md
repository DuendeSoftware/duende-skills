# Separate schemas for configuration (`idscfg`) and operational (`idsop`) stores

```csharp
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    .AddConfigurationStore(options =>
    {
        options.DefaultSchema = "idscfg";
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql =>
            {
                sql.MigrationsAssembly(migrationsAssembly);
                sql.MigrationsHistoryTable("__ConfigMigrationsHistory", "idscfg");
            });
    })
    .AddOperationalStore(options =>
    {
        options.DefaultSchema = "idsop";
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql =>
            {
                sql.MigrationsAssembly(migrationsAssembly);
                sql.MigrationsHistoryTable("__OperationalMigrationsHistory", "idsop");
            });

        options.EnableTokenCleanup = true;
    })
    .AddConfigurationStoreCache();

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

- `DefaultSchema` puts all tables of that DbContext in the schema.
- `MigrationsHistoryTable(name, schema)` gives each context its own `__EFMigrationsHistory` table in its own schema, so the two contexts don't share or clash on history.
- `MigrationsAssembly` is required because migrations live in the host project.
- On 8.1+ the methods are named `AddEntityFrameworkConfigurationStore`/`AddEntityFrameworkOperationalStore` (old names obsolete but working).

Create migrations (schema is baked into them, so set it before generating):

```shell
dotnet ef migrations add InitialIdentityServerConfigurationDb -c ConfigurationDbContext -o Data/Migrations/IdentityServer/ConfigurationDb
dotnet ef migrations add InitialIdentityServerOperationalDb -c PersistedGrantDbContext -o Data/Migrations/IdentityServer/OperationalDb
```

Apply them via your deploy pipeline (`dotnet ef database update -c ...` or migration bundles). EF creates the schemas automatically.
