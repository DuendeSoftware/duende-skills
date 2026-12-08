# Dynamic identity providers with EF Core

Dynamic providers are loaded from the configuration store on demand, per request, instead of being registered at startup. To switch:

1. Remove the static `AddGoogle`/`AddOpenIdConnect` registrations, or keep only a few if you really need them.
2. Add the EF configuration store and turn on caching.

```csharp
using Duende.IdentityServer.EntityFramework.DbContexts;
using Duende.IdentityServer.EntityFramework.Entities;
using Microsoft.EntityFrameworkCore;

var connectionString = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer(options =>
    {
        // Cache lifetime for dynamic provider and other config store lookups
        options.Caching.IdentityProviderCacheDuration = TimeSpan.FromMinutes(15);
    })
    .AddInMemoryIdentityResources(/* ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryClients(/* ... */)
    .AddConfigurationStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    .AddConfigurationStoreCache()                // caching for the EF config stores
    .AddIdentityProviderStoreCache<Duende.IdentityServer.EntityFramework.Stores.IdentityProviderStore>();

// Only the default authentication setup is needed; providers come from the DB
builder.Services.AddAuthentication();
```

`AddConfigurationStore` registers the EF `IIdentityProviderStore`. The OIDC dynamic provider type is supported out of the box.

## Migrations

```bash
dotnet ef migrations add Configuration -c ConfigurationDbContext -o Data/Migrations/Configuration
dotnet ef database update -c ConfigurationDbContext
```

## Seeding `demoidsrv`

```csharp
using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider.GetRequiredService<ConfigurationDbContext>();
    db.Database.Migrate();

    if (!db.IdentityProviders.Any(p => p.Scheme == "demoidsrv"))
    {
        var oidc = new Duende.IdentityServer.Models.OidcProvider
        {
            Scheme = "demoidsrv",
            DisplayName = "Duende Demo IdentityServer",
            Authority = "https://demo.duendesoftware.com",
            ClientId = "login",
            ResponseType = "id_token",
            Scope = "openid profile",
            Enabled = true
        };
        db.IdentityProviders.Add(oidc.ToEntity()); // Duende.IdentityServer.EntityFramework.Mappers
        db.SaveChanges();
    }
}
```

## Notes
- The callback path for each dynamic provider is `/federation/{scheme}/signin` by default, so register that redirect URI at the upstream provider, e.g. `https://identity.example.com/federation/demoidsrv/signin`.
- Your login page should list providers through `IIdentityProviderStore.GetAllSchemeNamesAsync()`, together with the static schemes.
- Because of caching, provider changes take effect only after the cache duration has passed.
