# Yes, you still need to run the EF migrations

Duende's EF stores share the database schema across all features. v8 adds tables and columns to the configuration and operational schemas, including the SAML service-provider tables and other new columns. The EF Core model in `Duende.IdentityServer.EntityFramework` 8.x expects them to exist, whether or not you use SAML. Queries and model validation fail if the tables are missing.

Note that your csproj still references 7.4.0. Update it first:

```xml
<PackageReference Include="Duende.IdentityServer" Version="8.0.0" />
<PackageReference Include="Duende.IdentityServer.EntityFramework" Version="8.0.0" />
```

Then create and apply migrations for both contexts:

```bash
dotnet ef migrations add UpdateToV8_Config -c ConfigurationDbContext -o Migrations/ConfigurationDb
dotnet ef migrations add UpdateToV8_Grants -c PersistedGrantDbContext -o Migrations/PersistedGrantDb
dotnet ef database update -c ConfigurationDbContext
dotnet ef database update -c PersistedGrantDbContext
```

- Review the generated migrations before you apply them, and back up the database first.
- For production, generate idempotent SQL scripts (`dotnet ef migrations script --idempotent`) for your DBA.
- Apply the schema before you deploy the v8 binaries. The changes are additive, so v7 nodes keep working during the rollout.
