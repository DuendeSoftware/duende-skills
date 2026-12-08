# Yes, run the migrations even if you don't use SAML

v8 adds SAML 2.0 support, and the IdentityServer EF model now includes SAML tables. EF Core expects the database schema to **match the model** whether or not you use the feature. That's why you get runtime errors about missing tables.

## Also: your project isn't on v8 yet

The `.csproj` you showed still references **7.4.0** and **net8.0**. Update it first. v8 requires .NET 10:

```xml
<TargetFramework>net10.0</TargetFramework>
...
<PackageReference Include="Duende.IdentityServer" Version="8.0.1" />
<PackageReference Include="Duende.IdentityServer.EntityFramework" Version="8.0.1" />
<PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" Version="10.0.0" />
<PackageReference Include="Microsoft.EntityFrameworkCore.Design" Version="10.0.0" />
```

Use the latest stable 8.x from NuGet. 8.0.1 is the latest at the time of writing.

## Two migrations, one per DbContext

```bash
# Configuration store: adds 8 SAML tables (service providers, endpoints, SamlSingleLogoutServices, ...)
dotnet ef migrations add Update_DuendeIdentityServer_v8_0 \
    -c ConfigurationDbContext -o Migrations/ConfigurationDb
dotnet ef database update -c ConfigurationDbContext

# Operational store: adds 3 SAML session tables
dotnet ef migrations add Update_DuendeIdentityServer_v8_0_Saml \
    -c PersistedGrantDbContext -o Migrations/PersistedGrantDb
dotnet ef database update -c PersistedGrantDbContext
```

- If you only use `AddOperationalStore` with in-memory clients and resources, the `PersistedGrantDbContext` migration is the one you must have. Run the configuration-store migration too if you use `AddConfigurationStore`.
- For production, review the generated migrations or create a script with `dotnet ef migrations script --idempotent` and apply it through your normal DBA process.
- Back up the database first.

## Then check

- The app starts, and token issuance and refresh (persisted grants) work.
- No `Invalid object name '...Saml...'` errors in the logs.
