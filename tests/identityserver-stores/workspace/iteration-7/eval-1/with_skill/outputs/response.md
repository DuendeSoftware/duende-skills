# EF Core configuration + operational stores on SQL Server

`Program.cs`:

```csharp
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("IdentityServer")
    ?? throw new InvalidOperationException("Connection string 'IdentityServer' not found.");

// Migrations live in this host project, not in Duende.IdentityServer.EntityFramework.dll
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    .AddConfigurationStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql =>
                sql.MigrationsAssembly(migrationsAssembly));
    })
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql =>
                sql.MigrationsAssembly(migrationsAssembly));

        options.EnableTokenCleanup = true;
        options.TokenCleanupInterval = 1800; // seconds = 30 minutes
    })
    .AddConfigurationStoreCache(); // optional but recommended: avoid DB hit on every token request

var app = builder.Build();

app.UseIdentityServer();

app.MapGet("/", () => "IdentityServer is running");

app.Run();

// Config class unchanged ...
```

Notes:
- `MigrationsAssembly(typeof(Program).Assembly.GetName().Name)` is the key line. Without it EF looks for migrations in the Duende EF assembly and `dotnet ef` / startup fail.
- `TokenCleanupInterval` is in **seconds** (1800 = 30 min). `FuzzTokenCleanupStart` defaults to `true`, which helps multi-node deployments.
- On IdentityServer 8.1+, the same methods are called `AddEntityFrameworkConfigurationStore` / `AddEntityFrameworkOperationalStore` (old names are `[Obsolete]` but still work).

## Create the migrations (from the host project folder)

```shell
dotnet ef migrations add InitialIdentityServerConfigurationDb \
  --context ConfigurationDbContext \
  --output-dir Data/Migrations/IdentityServer/ConfigurationDb

dotnet ef migrations add InitialIdentityServerOperationalDb \
  --context PersistedGrantDbContext \
  --output-dir Data/Migrations/IdentityServer/OperationalDb

dotnet ef database update --context ConfigurationDbContext
dotnet ef database update --context PersistedGrantDbContext
```

The csproj already references `Microsoft.EntityFrameworkCore.Design`, which `dotnet ef` needs. In production, apply migrations from a CI/CD step rather than `Database.Migrate()` at startup to avoid races between instances. You can seed `Config.Clients`/`ApiScopes`/`IdentityResources` with `.ToEntity()` into `ConfigurationDbContext` in a dev-only init step.
