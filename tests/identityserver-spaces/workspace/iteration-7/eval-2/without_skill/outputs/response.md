# Duende Spaces with SQLite, tenant at `/t/acme`

Note: the API names below are written from memory. Check them against the Duende.Spaces package docs before you rely on them.

```bash
dotnet add package Duende.Spaces
dotnet add package Duende.Spaces.EntityFramework
dotnet add package Microsoft.EntityFrameworkCore.Sqlite
```

```json
// appsettings.json
{
  "ConnectionStrings": { "Spaces": "Data Source=spaces.db" },
  "Logging": { "LogLevel": { "Default": "Information", "Microsoft.AspNetCore": "Warning" } },
  "AllowedHosts": "*"
}
```

```csharp
var builder = WebApplication.CreateBuilder(args);
var cs = builder.Configuration.GetConnectionString("Spaces");

builder.Services.AddSpaces(options =>
{
    options.PathPrefix = "/t";               // https://login.example.com/t/{space}
})
.AddEntityFrameworkStores(db => db.UseSqlite(cs));

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
    // do NOT set IssuerUri – issuer is per space
})
.AddSpaces(); // space-partitioned config/operational stores

builder.Services.AddRazorPages();
var app = builder.Build();

// Provision
using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider.GetRequiredService<SpacesDbContext>();
    await db.Database.MigrateAsync();
    var spaces = scope.ServiceProvider.GetRequiredService<ISpaceManager>();
    var acme = await spaces.FindByNameAsync("acme")
               ?? await spaces.CreateAsync(new Space { Name = "acme", DisplayName = "Acme" });

    using (spaces.UseSpace(acme))
    {
        var clients = scope.ServiceProvider.GetRequiredService<IClientManager>();
        await clients.CreateAsync(Config.Clients.First());
    }
}

// Middleware order: resolve the space first, so PathBase and issuer are set before IdentityServer runs
app.UseStaticFiles();
app.UseSpaces();          // resolves /t/acme, sets PathBase, 404 for unknown spaces
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapRazorPages();
app.Run();
```

Discovery is then at `https://login.example.com/t/acme/.well-known/openid-configuration`, with issuer `https://login.example.com/t/acme`. Space names are lowercase, so use `acme` in the URL and "Acme" as the display name.
