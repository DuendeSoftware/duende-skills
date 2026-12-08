# Duende IdentityServer with SQL storage (SQLite for local dev)

I'm not certain about the exact API of a product called "Duende Storage". The well-known, supported way to keep clients, resources, grants and sessions in SQL is the **Duende.IdentityServer.EntityFramework** package with the configuration store and the operational store. Here is how to set that up with SQLite.

## Packages
```xml
<ItemGroup>
  <PackageReference Include="Duende.IdentityServer" Version="8.0.0" />
  <PackageReference Include="Duende.IdentityServer.EntityFramework" Version="8.0.0" />
  <PackageReference Include="Microsoft.EntityFrameworkCore.Sqlite" Version="10.0.0" />
  <PackageReference Include="Microsoft.EntityFrameworkCore.Design" Version="10.0.0" />
</ItemGroup>
```

## appsettings.json
```json
"ConnectionStrings": { "IdentityServer": "Data Source=identityserver.db" }
```

## Program.cs
```csharp
using Duende.IdentityServer.EntityFramework.DbContexts;
using Duende.IdentityServer.EntityFramework.Mappers;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);
var cs = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer(o => o.EmitStaticAudienceClaim = true)
    .AddConfigurationStore(o =>
        o.ConfigureDbContext = b => b.UseSqlite(cs, sql => sql.MigrationsAssembly(migrationsAssembly)))
    .AddOperationalStore(o =>
    {
        o.ConfigureDbContext = b => b.UseSqlite(cs, sql => sql.MigrationsAssembly(migrationsAssembly));
        o.EnableTokenCleanup = true;
    })
    .AddServerSideSessions(); // stores sessions in the operational store

builder.Services.AddRazorPages();
var app = builder.Build();

if (app.Environment.IsDevelopment())
{
    using var scope = app.Services.CreateScope();
    scope.ServiceProvider.GetRequiredService<PersistedGrantDbContext>().Database.Migrate();
    var cfg = scope.ServiceProvider.GetRequiredService<ConfigurationDbContext>();
    cfg.Database.Migrate();
    if (!cfg.Clients.Any()) { foreach (var c in Config.Clients) cfg.Clients.Add(c.ToEntity()); }
    if (!cfg.IdentityResources.Any()) { foreach (var r in Config.IdentityResources) cfg.IdentityResources.Add(r.ToEntity()); }
    if (!cfg.ApiScopes.Any()) { foreach (var s in Config.ApiScopes) cfg.ApiScopes.Add(s.ToEntity()); }
    cfg.SaveChanges();
}

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapRazorPages();
app.Run();
```

Create the migrations:
```bash
dotnet ef migrations add InitialPersistedGrant -c PersistedGrantDbContext -o Migrations/PersistedGrantDb
dotnet ef migrations add InitialConfiguration -c ConfigurationDbContext -o Migrations/ConfigurationDb
```
Keep the `Config` class only as seed data. For production, use SQL Server or PostgreSQL instead of SQLite.
