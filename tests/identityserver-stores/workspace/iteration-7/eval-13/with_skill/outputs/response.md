# `AddConfigurationStore` obsolete in IdentityServer 8.1

**No, EF Core is not deprecated.** It's a rename only. IdentityServer 8.1 introduced Duende Storage, an opt-in persistence provider registered with `AddConfigurationStorage` / `AddOperationalStorage`. Because those names were easy to confuse with `AddConfigurationStore` / `AddOperationalStore`, the EF Core registrations were renamed:

| Old (obsolete in 8.1, still works) | New |
|---|---|
| `AddConfigurationStore(...)` | `AddEntityFrameworkConfigurationStore(...)` |
| `AddOperationalStore(...)` | `AddEntityFrameworkOperationalStore(...)` |

Options, DbContexts (`ConfigurationDbContext`, `PersistedGrantDbContext`), tables and migrations are unchanged — just swap the method names:

```csharp
var connectionString = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    .AddEntityFrameworkConfigurationStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    .AddEntityFrameworkOperationalStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly));
        options.EnableTokenCleanup = true;
    })
    .AddConfigurationStoreCache();
```

(Also bump your package references to `Duende.IdentityServer` / `Duende.IdentityServer.EntityFramework` 8.1.x — your csproj currently says 8.0.0.)

Things to know:
- The EF provider remains fully supported. Duende Storage is an **alternative**, not a replacement. Choose it if you want configuration admin APIs, schema-validated data extensions, storage pools, or **Spaces** (multi-tenancy) — EF stores aren't space-aware and fail at startup with `AddSpaces`.
- Moving from EF to Duende Storage is a planned data migration, not an in-place upgrade (no automated tool).
- 8.1 also has a schema change for the operational store if you use server-side sessions (`Version` column on `ServerSideSessions`), so add a new migration after upgrading:
  ```shell
  dotnet ef migrations add UpgradeToV81 -c PersistedGrantDbContext
  dotnet ef migrations add UpgradeToV81 -c ConfigurationDbContext
  ```
  Review the generated SQL and run it via your deployment pipeline.
