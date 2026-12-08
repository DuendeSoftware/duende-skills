# Separate databases for configuration and operational stores

## `appsettings.json`

```json
{
  "ConnectionStrings": {
    "IdentityServer": "Server=localhost;Database=IdentityServerDb;Trusted_Connection=True;MultipleActiveResultSets=true;TrustServerCertificate=True",
    "ConfigDb": "Server=localhost;Database=IdentityServerConfig;Trusted_Connection=True;MultipleActiveResultSets=true;TrustServerCertificate=True",
    "OpsDb": "Server=localhost;Database=IdentityServerOps;Trusted_Connection=True;MultipleActiveResultSets=true;TrustServerCertificate=True"
  },
  "Redis": {
    "ConnectionString": "localhost:6379"
  },
  "Logging": {
    "LogLevel": {
      "Default": "Information",
      "Microsoft.AspNetCore": "Warning"
    }
  },
  "AllowedHosts": "*"
}
```

## `Program.cs`

```csharp
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var configDb = builder.Configuration.GetConnectionString("ConfigDb")
    ?? throw new InvalidOperationException("Missing ConfigDb connection string");
var opsDb = builder.Configuration.GetConnectionString("OpsDb")
    ?? throw new InvalidOperationException("Missing OpsDb connection string");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    .AddConfigurationStore(options =>
    {
        options.DefaultSchema = "config";
        options.ConfigureDbContext = b =>
            b.UseSqlServer(configDb, sql =>
            {
                sql.MigrationsAssembly(migrationsAssembly);
                sql.MigrationsHistoryTable("__ConfigMigrationsHistory", "config");
            });
    })
    .AddOperationalStore(options =>
    {
        options.DefaultSchema = "ops";
        options.ConfigureDbContext = b =>
            b.UseSqlServer(opsDb, sql =>
            {
                sql.MigrationsAssembly(migrationsAssembly);
                sql.MigrationsHistoryTable("__OperationalMigrationsHistory", "ops");
            });

        options.EnableTokenCleanup = true;
    })
    .AddConfigurationStoreCache();

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

## Migrations

```shell
dotnet ef migrations add InitialConfiguration -c ConfigurationDbContext -o Data/Migrations/IdentityServer/ConfigurationDb
dotnet ef migrations add InitialOperational -c PersistedGrantDbContext -o Data/Migrations/IdentityServer/OperationalDb

dotnet ef database update -c ConfigurationDbContext
dotnet ef database update -c PersistedGrantDbContext
```

Each context migrates its own database and records history in its own schema'd table. `MigrationsAssembly` is required because migrations live in the host project. On 8.1+, the methods are `AddEntityFrameworkConfigurationStore`/`AddEntityFrameworkOperationalStore`. Keep secrets (production connection strings) out of `appsettings.json` — use user-secrets/Key Vault/environment variables.
