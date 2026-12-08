# EF-backed client configuration store for DCR

In-memory stores lose registrations on restart and aren't shared across nodes. DCR writes clients via `IClientConfigurationStore`; IdentityServer must read clients from the **same** database, so move IdentityServer's client store to EF too.

## Packages

```bash
dotnet add package Duende.IdentityServer.Configuration
dotnet add package Duende.IdentityServer.Configuration.EntityFramework
dotnet add package Duende.IdentityServer.EntityFramework
dotnet add package Microsoft.EntityFrameworkCore.SqlServer
dotnet add package Microsoft.EntityFrameworkCore.Design
dotnet add package Microsoft.AspNetCore.Authentication.JwtBearer
```

## appsettings.json

```json
"ConnectionStrings": {
  "IdentityServer": "Server=...;Database=IdentityServer;..."
}
```

## Program.cs

```csharp
var connectionString = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer()
    // Clients, resources and scopes from the database (replaces AddInMemory*)
    .AddConfigurationStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    // Grants, keys, etc.
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(migrationsAssembly));
        options.EnableTokenCleanup = true;
    });

// DCR + EF-backed IClientConfigurationStore (uses the ConfigurationDbContext)
builder.Services.AddIdentityServerConfiguration()
    .AddClientConfigurationStore();

builder.Services.AddAuthentication()
    .AddJwtBearer("dcr", o =>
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

builder.Services.AddRazorPages();

var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapRazorPages();
app.MapDynamicClientRegistration().RequireAuthorization("dcr");
app.Run();
```

## Migrations & seeding

```bash
dotnet ef migrations add InitialConfiguration -c ConfigurationDbContext -o Migrations/ConfigurationDb
dotnet ef migrations add InitialPersistedGrant -c PersistedGrantDbContext -o Migrations/PersistedGrantDb
dotnet ef database update -c ConfigurationDbContext
dotnet ef database update -c PersistedGrantDbContext
```

Seed your existing static clients (`web.app`, `dcr.manager`), identity resources and API scopes into `ConfigurationDbContext` once (e.g. a seeding step using `client.ToEntity()` from `Duende.IdentityServer.EntityFramework.Mappers`), instead of `AddInMemory*`.

## Notes
- Generated client secrets are stored hashed — never plaintext.
- Use `RequireAuthorization` on the endpoint; persistence doesn't replace access control.
- Consider caching (`AddConfigurationStoreCache()`) but keep cache durations short so new DCR clients are visible quickly.
- Requires Standard edition or higher.
