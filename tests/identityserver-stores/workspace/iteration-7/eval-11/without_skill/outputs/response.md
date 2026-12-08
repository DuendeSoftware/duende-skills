# Separate databases for configuration and operational stores

## appsettings.json

```json
{
  "ConnectionStrings": {
    "IdentityServer": "Server=localhost;Database=IdentityServerDb;Trusted_Connection=True;MultipleActiveResultSets=true;TrustServerCertificate=True",
    "ConfigDb": "Server=localhost;Database=IdentityServerConfig;Trusted_Connection=True;MultipleActiveResultSets=true;TrustServerCertificate=True",
    "OpsDb": "Server=localhost;Database=IdentityServerOps;Trusted_Connection=True;MultipleActiveResultSets=true;TrustServerCertificate=True"
  },
  "Redis": { "ConnectionString": "localhost:6379" },
  "Logging": { "LogLevel": { "Default": "Information", "Microsoft.AspNetCore": "Warning" } },
  "AllowedHosts": "*"
}
```

## Program.cs

```csharp
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var configDb = builder.Configuration.GetConnectionString("ConfigDb")
    ?? throw new InvalidOperationException("Missing ConfigDb");
var opsDb = builder.Configuration.GetConnectionString("OpsDb")
    ?? throw new InvalidOperationException("Missing OpsDb");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    .AddConfigurationStore(options =>
    {
        options.DefaultSchema = "config";
        options.ConfigureDbContext = b => b.UseSqlServer(configDb, sql =>
        {
            sql.MigrationsAssembly(migrationsAssembly);
            sql.MigrationsHistoryTable("__EFMigrationsHistory", "config");
        });
    })
    .AddOperationalStore(options =>
    {
        options.DefaultSchema = "ops";
        options.ConfigureDbContext = b => b.UseSqlServer(opsDb, sql =>
        {
            sql.MigrationsAssembly(migrationsAssembly);
            sql.MigrationsHistoryTable("__EFMigrationsHistory", "ops");
        });
        options.EnableTokenCleanup = true;
    });

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

## Migrations

```bash
dotnet ef migrations add InitialConfiguration -c ConfigurationDbContext -o Data/Migrations/Configuration
dotnet ef migrations add InitialPersistedGrant -c PersistedGrantDbContext -o Data/Migrations/PersistedGrant
dotnet ef database update -c ConfigurationDbContext
dotnet ef database update -c PersistedGrantDbContext
```

Each context tracks its migrations in its own `__EFMigrationsHistory` table (`config.__EFMigrationsHistory` and `ops.__EFMigrationsHistory`), so they never conflict.
