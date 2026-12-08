# EF-backed client configuration store for DCR

In-memory stores lose dynamically registered clients on restart and aren't shared across nodes. Use the EF implementation of `IClientConfigurationStore`, and make IdentityServer read clients from the same database.

## Packages

```bash
dotnet add package Duende.IdentityServer.Configuration
dotnet add package Duende.IdentityServer.Configuration.EntityFramework
dotnet add package Duende.IdentityServer.EntityFramework
dotnet add package Microsoft.EntityFrameworkCore.SqlServer
dotnet add package Microsoft.EntityFrameworkCore.Design
```

## appsettings.json

```json
"ConnectionStrings": {
  "IdentityServer": "Server=...;Database=IdentityServer;Trusted_Connection=True;TrustServerCertificate=True"
}
```

## Program.cs

```csharp
var connectionString = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    // Clients/resources now come from the database (ConfigurationDbContext)
    .AddConfigurationStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(migrationsAssembly));
    });

// DCR + EF-backed IClientConfigurationStore (writes to the same ConfigurationDbContext)
builder.Services.AddIdentityServerConfiguration()
    .AddClientConfigurationStore();

builder.Services.AddAuthentication().AddJwtBearer("dcr", o =>
{
    o.Authority = "https://identity.example.com";
    o.Audience = "IdentityServer.Configuration";
    o.TokenValidationParameters.ValidTypes = ["at+jwt"];
});
builder.Services.AddAuthorization(o => o.AddPolicy("dcr", p =>
{
    p.AddAuthenticationSchemes("dcr");
    p.RequireAuthenticatedUser();
    p.RequireClaim("scope", "IdentityServer.Configuration");
}));

var app = builder.Build();
app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapRazorPages();
app.MapDynamicClientRegistration().RequireAuthorization("dcr");
app.Run();
```

`AddClientConfigurationStore()` needs the `ConfigurationDbContext` registered (here via `AddConfigurationStore`), so the DCR store and IdentityServer's client store share one database: clients registered at `/connect/dcr` are immediately usable.

## Migrations

```bash
dotnet ef migrations add InitialConfiguration -c ConfigurationDbContext -o Migrations/Configuration
dotnet ef migrations add InitialPersistedGrant -c PersistedGrantDbContext -o Migrations/PersistedGrant
dotnet ef database update -c ConfigurationDbContext
dotnet ef database update -c PersistedGrantDbContext
```

Seed the existing static clients (`web.app`, `dcr.manager`) and scopes into the database once instead of `AddInMemory*`.

Notes: requires Standard edition or higher; generated client secrets are stored hashed; consider enabling caching (`AddConfigurationStoreCache()`) but be aware of cache delay for new registrations.
