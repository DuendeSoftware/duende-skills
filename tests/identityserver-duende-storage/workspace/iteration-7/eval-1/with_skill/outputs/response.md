# Duende Storage with SQLite (local dev)

Duende Storage ships with IdentityServer 8.1, so upgrade to 8.1 first. SQLite works for **local development and automated tests only**. In production, use SQL Server (`Duende.Storage.MsSql`), PostgreSQL (`Duende.Storage.PostgreSql`) or Oracle (`Duende.Storage.Oracle`).

## Packages

```bash
dotnet add package Duende.IdentityServer --version 8.1.0
dotnet add package Duende.Storage.Sqlite
```

```xml
<ItemGroup>
  <PackageReference Include="Duende.IdentityServer" Version="8.1.0" />
  <PackageReference Include="Duende.Storage.Sqlite" Version="8.1.0" />
</ItemGroup>
```

## appsettings.Development.json

```json
{
  "ConnectionStrings": {
    "IdentityServer": "Data Source=identityserver.db"
  }
}
```

## Program.cs

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;
using Duende.Storage.Schema;
using Duende.Storage.Sqlite;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("IdentityServer")
    ?? throw new InvalidOperationException("IdentityServer connection string is missing.");

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
})
    // AddStorage only picks the database provider for the default instance...
    .AddStorage(storage => storage.AddSqlite(o => o.ConnectionString = connectionString))
    // ...these two calls route the data to it:
    .AddConfigurationStorage()   // clients, resources, scopes, IdPs, CORS + admin APIs (IClientAdmin, ...)
    .AddOperationalStorage()     // grants, device codes, PAR, server-side sessions, signing keys
    .AddServerSideSessions();    // needed to actually turn on server-side sessions

builder.Services.AddRazorPages();

var app = builder.Build();

if (app.Environment.IsDevelopment())
{
    // Dev / single process only. In shared environments, migrate in the pipeline (duende storage migrate).
    await app.Services.GetRequiredService<IStorageInstanceSchema>()
        .MigrateAsync(CancellationToken.None);

    await SeedData.EnsureSeededAsync(app.Services);
}

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapRazorPages();

app.Run();
```

## Seeding through the admin APIs (replaces `Config` / `AddInMemory*`)

Create scopes and identity resources before the clients that use them. Check every `SaveResult`.

```csharp
using Duende.IdentityServer.Admin;
using Duende.IdentityServer.Admin.ApiScopes;
using Duende.IdentityServer.Admin.Clients;
using Duende.IdentityServer.Admin.IdentityResources;

public static class SeedData
{
    public static async Task EnsureSeededAsync(IServiceProvider services, CancellationToken ct = default)
    {
        using var scope = services.CreateScope();
        var sp = scope.ServiceProvider;
        var identityResources = sp.GetRequiredService<IIdentityResourceAdmin>();
        var apiScopes = sp.GetRequiredService<IApiScopeAdmin>();
        var clients = sp.GetRequiredService<IClientAdmin>();

        foreach (var (name, claims) in new[]
        {
            ("openid", new[] { "sub" }),
            ("profile", new[] { "name", "family_name", "given_name", "website" }),
            ("email", new[] { "email", "email_verified" })
        })
        {
            if ((await identityResources.GetByNameAsync(name, ct)).Found) continue;
            Ensure(await identityResources.CreateAsync(
                new CreateIdentityResource { Name = name, UserClaims = claims }, ct));
        }

        if (!(await apiScopes.GetByNameAsync("api1", ct)).Found)
            Ensure(await apiScopes.CreateAsync(
                new CreateApiScope { Name = "api1", DisplayName = "My API" }, ct));

        if (!(await clients.GetByClientIdAsync("web", ct)).Found)
        {
            Ensure(await clients.CreateAsync(new CreateClient
            {
                ClientId = "web",
                ClientName = "Web App",
                AllowedGrantTypes = ["authorization_code"],
                RequirePkce = true,
                // Plaintext goes in and is hashed on write. Load it from user-secrets/vault, not source.
                ClientSecrets = [ new CreateClientSecret { PlaintextValue = "secret" } ],
                RedirectUris = ["https://localhost:5002/signin-oidc"],
                PostLogoutRedirectUris = ["https://localhost:5002/signout-callback-oidc"],
                AllowedScopes = ["openid", "profile", "email", "api1"]
            }, ct));
        }
    }

    static void Ensure<T>(SaveResult<T> r)
    {
        if (!r.IsSuccess)
            throw new InvalidOperationException("Seeding failed: " + string.Join(", ", r.Errors));
    }
}
```

## Notes
- You can also keep the code-based clients while testing: `.AddConfigurationStorage().AddOperationalStorage().AddInMemoryClients(Config.Clients)` replaces only the client store.
- A background purge job cleans up expired operational data every hour by default. To change it, configure `StoragePurgeOptions`.
- To migrate outside the app: `dotnet tool install --global Duende.Cli` → `duende storage migrate --provider sqlite --connection-string "Data Source=identityserver.db"`.
- For tests, use `AddSqliteInMemory()`. Don't use `Data Source=:memory:`.
- Duende Storage is optional. EF Core stores are still fully supported.
