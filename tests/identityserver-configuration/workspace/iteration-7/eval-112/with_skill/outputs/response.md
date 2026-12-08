# EF Core store registration in IdentityServer 8.1

## Method names

In 8.1 use:

```csharp
builder.Services.AddIdentityServer()
    .AddEntityFrameworkConfigurationStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    .AddEntityFrameworkOperationalStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(migrationsAssembly));
        options.EnableTokenCleanup = true;
    });
```

## What changed

- `AddConfigurationStore` / `AddOperationalStore` were renamed to **`AddEntityFrameworkConfigurationStore`** / **`AddEntityFrameworkOperationalStore`**, making it explicit they're the EF Core provider (8.1 also introduced Duende Storage as an alternative store).
- The old names **still work but are marked `[Obsolete]`** — you'll get compiler warnings (errors if you use `TreatWarningsAsErrors`). Options, schema and migrations are unchanged; it's a rename.

## Spaces – yes, there's an issue

The EF Core stores are **not partitioned by Space**. If you register them together with `AddSpaces`, the host **fails at startup**. Spaces (preview) requires **Duende Storage**, which isolates configuration and operational data per space. So enabling Spaces later means migrating from the EF stores to Duende Storage (and moving your clients/resources/grants data).

Other Spaces considerations:
- Leave `IssuerUri` unset (startup fails if set unless `SpacesOptions.AllowSharedIssuerUri = true`).
- A custom `ISigningKeyStore` must partition keys per space.
- Spaces/multi-issuer need the appropriate license (Multi-Tenancy add-on).

If Spaces is on your roadmap, consider starting on Duende Storage now to avoid a later migration.
