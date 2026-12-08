# IdentityServer with EF Core stores (SQL Server)

```csharp
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("IdentityServer")
    ?? throw new InvalidOperationException("Missing ConnectionStrings:IdentityServer");

// Migrations live in this host project, so point EF at this assembly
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
        options.TokenCleanupInterval = 1800; // seconds = 30 minutes
    });

var app = builder.Build();

app.UseIdentityServer();

app.MapGet("/", () => "IdentityServer is running");

app.Run();

// Config class unchanged...
```

## Create the migrations

```bash
dotnet tool install --global dotnet-ef
dotnet ef migrations add InitialConfiguration -c ConfigurationDbContext -o Data/Migrations/Configuration
dotnet ef migrations add InitialPersistedGrant -c PersistedGrantDbContext -o Data/Migrations/PersistedGrant
dotnet ef database update -c ConfigurationDbContext
dotnet ef database update -c PersistedGrantDbContext
```

Notes:
- `MigrationsAssembly` is required because the DbContexts live in `Duende.IdentityServer.EntityFramework`, but the migrations are generated in your host project.
- `Microsoft.EntityFrameworkCore.Design` is already referenced, which `dotnet ef` needs.
- `TokenCleanupInterval` is in seconds (default 3600).
- You can seed from `Config` at startup (apply migrations, then add `Config.Clients`, etc. with `.ToEntity()` when tables are empty).
