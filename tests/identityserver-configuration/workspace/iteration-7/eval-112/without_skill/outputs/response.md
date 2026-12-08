# EF Core store registration in IdentityServer 8.1

As far as I know, the registration methods are still the familiar ones from `Duende.IdentityServer.EntityFramework`:

```csharp
var cs = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    .AddConfigurationStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(cs,
            sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(cs,
            sql => sql.MigrationsAssembly(migrationsAssembly));
        options.EnableTokenCleanup = true;
        options.TokenCleanupInterval = 3600;
    });
```

I'm not certain about every API detail of the 8.1 release. If 8.1 renamed or consolidated these extension methods (for example, to align them with the new Duende Storage abstractions), the old names would most likely still exist as `[Obsolete]` forwarders, and the compiler warning will name the replacement. Check the 8.1 release notes or upgrade guide, and treat obsolete warnings as the source of truth.

Each 8.x upgrade usually also includes **schema changes**. Generate and apply new migrations for both `ConfigurationDbContext` and `PersistedGrantDbContext` (`dotnet ef migrations add Update8_1 -c ...`) and review them before you deploy.

## Turning on Spaces later
"Spaces" (multi-tenancy/isolated configuration spaces) changes how configuration and operational data are partitioned. Things to watch for:
- **Schema/data migration:** existing rows probably need a space identifier. Plan a migration that assigns existing clients, resources, grants and keys to a default space.
- **Store choice:** check that your chosen store (EF Core vs. Duende Storage) supports Spaces. Some newer features target Duende Storage first, and the EF Core stores might not support them, or might need a different registration method.
- **Keys and issuer:** per-space signing keys and issuer URIs affect discovery, token validation in APIs, and existing tokens or sessions.
- **Licensing:** this may need a specific edition.

Recommendation: before you commit to the EF Core registration, check the 8.1 docs for Spaces compatibility with your store. If Spaces needs Duende Storage, it may be easier to adopt it now than to migrate later.
