# Fixing "No database provider has been configured for this DbContext"

That error means `ConfigureDbContext` wasn't set (or didn't call a provider like `UseSqlServer`) for one of the stores. And without `MigrationsAssembly`, EF looks for migrations in `Duende.IdentityServer.EntityFramework.dll` and `dotnet ef migrations add` fails. Configure both stores fully:

```csharp
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("IdentityServer")
    ?? throw new InvalidOperationException("Connection string 'IdentityServer' not found.");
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
    });

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

(Wrong: `options.ConfigureDbContext = b => b.UseSqlServer(connectionString);` — works at runtime but migrations won't be found; and omitting `ConfigureDbContext` entirely gives your error.)

## Migration commands

Install the tool once (`Microsoft.EntityFrameworkCore.Design` is already in the csproj):

```shell
dotnet tool install --global dotnet-ef
```

From the host project directory:

```shell
dotnet ef migrations add InitialIdentityServerConfigurationDb \
  --context ConfigurationDbContext \
  --output-dir Data/Migrations/IdentityServer/ConfigurationDb

dotnet ef migrations add InitialIdentityServerOperationalDb \
  --context PersistedGrantDbContext \
  --output-dir Data/Migrations/IdentityServer/OperationalDb
```

Apply:

```shell
dotnet ef database update --context ConfigurationDbContext
dotnet ef database update --context PersistedGrantDbContext
```

For production, generate an idempotent script or bundle and run it in CI/CD instead of calling `Database.Migrate()` at startup:

```shell
dotnet ef migrations script --idempotent --context PersistedGrantDbContext -o ops.sql
```

On IdentityServer 8.1+, prefer `AddEntityFrameworkConfigurationStore`/`AddEntityFrameworkOperationalStore` (same options; old names are obsolete).
