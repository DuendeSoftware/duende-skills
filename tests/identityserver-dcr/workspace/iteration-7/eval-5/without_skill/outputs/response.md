# EF-backed client configuration store for DCR

DCR writes new clients through `IClientConfigurationStore`. For production use the EF implementation in `Duende.IdentityServer.Configuration.EntityFramework`, and make IdentityServer itself read clients from the same EF configuration database (otherwise registered clients are never seen by the token endpoint).

## Packages

```xml
<PackageReference Include="Duende.IdentityServer" Version="8.0.0" />
<PackageReference Include="Duende.IdentityServer.EntityFramework" Version="8.0.0" />
<PackageReference Include="Duende.IdentityServer.Configuration" Version="8.0.0" />
<PackageReference Include="Duende.IdentityServer.Configuration.EntityFramework" Version="8.0.0" />
<PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" Version="10.0.0" />
<PackageReference Include="Microsoft.EntityFrameworkCore.Design" Version="10.0.0" />
<PackageReference Include="Microsoft.AspNetCore.Authentication.JwtBearer" Version="10.0.0" />
```

## appsettings.json

```json
"ConnectionStrings": {
  "IdentityServer": "Server=...;Database=IdentityServer;..."
}
```

## Program.cs

```csharp
var cs = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(/* ... */)
    .AddInMemoryApiScopes(/* ... */)
    // Replace AddInMemoryClients with the EF configuration store
    .AddConfigurationStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(cs,
            sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(cs,
            sql => sql.MigrationsAssembly(migrationsAssembly));
    });

builder.Services.AddIdentityServerConfiguration()
    .AddClientConfigurationStore(); // EF-backed IClientConfigurationStore, uses ConfigurationDbContext

builder.Services.AddAuthentication()
    .AddJwtBearer("dcr", o =>
    {
        o.Authority = "https://identity.example.com";
        o.MapInboundClaims = false;
        o.TokenValidationParameters.ValidateAudience = false;
    });
builder.Services.AddAuthorization(o => o.AddPolicy("dcr", p =>
{
    p.AddAuthenticationSchemes("dcr");
    p.RequireClaim("scope", "IdentityServer.Configuration");
}));

var app = builder.Build();
// ... middleware ...
app.MapDynamicClientRegistration().RequireAuthorization("dcr");
```

The existing static clients (`web.app`, `dcr.manager`) must now be seeded into the database (one-time seed on startup, or a migration script) since `AddInMemoryClients` is removed. You can also keep identity resources/scopes in EF.

## Migrations

```bash
dotnet ef migrations add InitialConfiguration -c ConfigurationDbContext -o Data/Migrations/Configuration
dotnet ef migrations add InitialPersistedGrant -c PersistedGrantDbContext -o Data/Migrations/PersistedGrant
dotnet ef database update -c ConfigurationDbContext
dotnet ef database update -c PersistedGrantDbContext
```

## Tips
- Consider enabling client store caching (`.AddConfigurationStoreCache()`) but keep the expiration short so new DCR clients appear quickly.
- Secrets are stored hashed; the plaintext secret is returned only once in the DCR response.
- Keep DCR endpoint protected with the policy above.
