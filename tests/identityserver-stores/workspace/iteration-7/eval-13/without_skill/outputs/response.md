# `AddConfigurationStore` obsolete warning in IdentityServer 8.1

I can't confirm the exact 8.1 API change from memory, so check the obsolete message text, which normally names the replacement. Here's how to read it.

**No, EF Core is not deprecated.** An `[Obsolete]` on a registration extension method usually means the API was renamed or moved, not that the EF Core integration is going away. `Duende.IdentityServer.EntityFramework` is still the supported, first-party persistence option.

What to do:
1. Hover the warning or build and read the message. It names the new method or overload, for example a new builder-based registration or an options overload.
2. Switch to that API. The options stay the same (`ConfigureDbContext`, `DefaultSchema`, `MigrationsAssembly`, and so on), so it's mostly a mechanical change:

```csharp
var cs = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    // replace with the method named in the obsolete message
    .AddConfigurationStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly));
    });
```

3. Note that your csproj references 8.0.0. Upgrade `Duende.IdentityServer` and `Duende.IdentityServer.EntityFramework` together to 8.1.x so they stay in step.
4. Read the 8.1 release notes and upgrade guide for any schema changes. If there are any, add a new migration for both contexts:

```bash
dotnet ef migrations add IdentityServer81 -c ConfigurationDbContext
dotnet ef migrations add IdentityServer81 -c PersistedGrantDbContext
```

An obsolete warning still compiles, so you can move over step by step. Don't suppress it for good.
