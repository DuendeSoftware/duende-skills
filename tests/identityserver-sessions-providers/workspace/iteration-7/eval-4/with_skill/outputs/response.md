# Moving to dynamic identity providers (EF Core)

Dynamic providers need the Advanced or Custom Edition (or legacy Enterprise). They are loaded from the configuration store at runtime, so you no longer register hundreds of handlers at startup, and changes don't need a restart.

## Program.cs

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;
using Serilog;

var builder = WebApplication.CreateBuilder(args);
builder.Host.UseSerilog((ctx, lc) => lc.WriteTo.Console().ReadFrom.Configuration(ctx.Configuration));

var connectionString = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer(options =>
    {
        // optional: callback prefix, default "/federation"
        // options.DynamicProviders.PathPrefix = "/federation";
        options.DynamicProviders.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
    })
    .AddInMemoryIdentityResources(/* unchanged */)
    .AddInMemoryApiScopes(/* unchanged */)
    .AddInMemoryClients(/* unchanged */)
    // Configuration store holds IdentityProviders table
    .AddConfigurationStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    // Cache provider lookups (otherwise loaded from DB per request)
    .AddConfigurationStoreCache();

builder.Services.Configure<Duende.IdentityServer.Configuration.IdentityServerOptions>(o =>
    o.Caching.IdentityProviderCacheDuration = TimeSpan.FromMinutes(15)); // optional tuning

// Static AddGoogle / AddOpenIdConnect("EntraId") registrations removed —
// they become rows in the IdentityProviders table.
builder.Services.AddAuthentication();

builder.Services.AddRazorPages();

var app = builder.Build();

if (args.Contains("/seed"))
{
    await SeedData.EnsureSeedData(app);
}

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapRazorPages();
app.Run();
```

Migrations:

```bash
dotnet ef migrations add Configuration -c ConfigurationDbContext -o Migrations/ConfigurationDb
dotnet ef database update -c ConfigurationDbContext
```

## Seeding `demoidsrv`

```csharp
using Duende.IdentityServer.EntityFramework.DbContexts;
using Duende.IdentityServer.EntityFramework.Mappers;
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;

public static class SeedData
{
    public static async Task EnsureSeedData(WebApplication app)
    {
        using var scope = app.Services.CreateScope();
        var context = scope.ServiceProvider.GetRequiredService<ConfigurationDbContext>();
        await context.Database.MigrateAsync();
        await SeedDynamicProviders(context);
    }

    private static async Task SeedDynamicProviders(ConfigurationDbContext context)
    {
        if (!context.IdentityProviders.Any(p => p.Scheme == "demoidsrv"))
        {
            context.IdentityProviders.Add(new OidcProvider
            {
                Scheme = "demoidsrv",
                DisplayName = "IdentityServer (dynamic)",
                Authority = "https://demo.duendesoftware.com",
                ClientId = "login",
                ResponseType = "id_token",
                Scope = "openid profile",
                Enabled = true
            }.ToEntity());

            await context.SaveChangesAsync();
        }
    }
}
```

The callback URLs follow `~/federation/demoidsrv/signin`, `/signout-callback` and `/signout`. Register those URLs with the upstream provider.

## Login page: list static and dynamic providers

```csharp
var schemes = await _schemeProvider.GetAllSchemesAsync();
var providers = schemes.Where(x => x.DisplayName != null)
    .Select(x => new ExternalProvider { DisplayName = x.DisplayName ?? x.Name, AuthenticationScheme = x.Name })
    .ToList();

var dynamicSchemes = (await _identityProviderStore.GetAllSchemeNamesAsync())
    .Where(x => x.Enabled)
    .Select(x => new ExternalProvider { AuthenticationScheme = x.Scheme, DisplayName = x.DisplayName });
providers.AddRange(dynamicSchemes);
```

## Notes
- `IIdentityProviderStore` is read-only. To add, update or delete providers, write to `ConfigurationDbContext.IdentityProviders` directly, for example from an admin tool. With caching enabled, changes appear once the cache entry expires.
- Move EntraId into the table as an `OidcProvider` row. Google isn't OIDC-shaped, so to load it dynamically you need a custom provider type (`AddProviderType<GoogleHandler, GoogleOptions, GoogleIdentityProvider>`). Alternatively, keep that single provider static.
- Client secrets in the table are stored in a recoverable form, so protect the database.
