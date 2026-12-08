# Duende Spaces with SQLite: Acme at `https://login.example.com/t/acme`

Spaces are part of the Multi-Tenancy add-on (IdentityServer 8.1). They ship inside `Duende.IdentityServer`, so there is no separate `Duende.Spaces` package to install. You do need Duende Storage:

```bash
dotnet add package Duende.IdentityServer
dotnet add package Duende.Storage.Sqlite
```

## appsettings.json

```json
{
  "ConnectionStrings": { "Storage": "Data Source=identityserver.db" },
  "Logging": { "LogLevel": { "Default": "Information", "Microsoft.AspNetCore": "Warning" } },
  "AllowedHosts": "*"
}
```

## Program.cs

```csharp
using System.Net;
using Duende.IdentityServer.Models;
using Duende.Spaces;
using Duende.Storage;
using Microsoft.AspNetCore.HttpOverrides;

var builder = WebApplication.CreateBuilder(args);
var connectionString = builder.Configuration.GetConnectionString("Storage")!;

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
    // Leave IssuerUri unset: the Acme issuer becomes https://login.example.com/t/acme
})
    .AddServerSideSessions()
    .AddStorage(storage => storage.AddSqlite(o => o.ConnectionString = connectionString))
    .AddConfigurationStorage()
    .AddOperationalStorage()
    .AddSpaces(options =>
    {
        options.SpacePathPrefix = "/t";     // default, lowercase
        options.FallbackToDefault = false;  // unknown spaces => 404
    });

builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedHost | ForwardedHeaders.XForwardedProto;
    options.KnownProxies.Add(IPAddress.Parse("203.0.113.42")); // your reverse proxy
    options.ForwardLimit = 1;
});

builder.Services.AddRazorPages();

var app = builder.Build();

// Dev only. In production, run the migration as a deployment step.
await app.Services.GetRequiredService<IStorageInstanceSchema>().MigrateAsync(CancellationToken.None);

// Provision the Acme space. Check first so a rerun doesn't create a duplicate.
// Run this from one process only (startup or deploy job), not from every node at once.
var ct = CancellationToken.None;
var spaces = app.Services.GetRequiredService<ISpaceAdmin>();
var existing = await spaces.QueryAsync(
    QueryRequest.Create<SpaceFilter, SpaceSortField>(new SpaceFilter { Name = "Acme" }), ct);

if (!existing.Results.Any(s => string.Equals(s.Name, "Acme", StringComparison.Ordinal)))
{
    var result = await spaces.CreateAsync(new CreateSpace
    {
        Name = "Acme",
        MatchPatterns =
        [
            new SpaceMatchPattern { Origin = "https://login.example.com", Path = "/acme" }
        ]
    }, ct);
    if (!result.IsSuccess)
        throw new InvalidOperationException($"Could not create the Acme space: {result.Errors}");
}

// Middleware order matters
app.UseForwardedHeaders();   // 1. Restores the public scheme and host first
app.UseStaticFiles();
app.UseSpaceResolution();    // 2. Resolves /t/acme and moves it into PathBase. Must run before routing
app.UseRouting();            // 3.
app.UseIdentityServer();     // 4. Must come after UseSpaceResolution (issuer and cookie paths depend on it)
app.UseAuthorization();
app.MapRazorPages();

app.Run();
```

## Notes

- **How a request resolves.** The pattern needs both the origin and the path to match. `https://login.example.com/t/acme/.well-known/openid-configuration` resolves to Acme's storage pool, and discovery returns `issuer: https://login.example.com/t/acme`.
- **Lowercase only.** Match patterns must be lowercase, so a request to `/t/Acme` returns 404.
- **Clients.** The in-memory `Config.Clients` no longer applies once you use storage. Seed Acme's clients into Acme's space with `using (accessor.SetSpace(acmeSpaceId)) { /* create clients via configuration storage */ }`.
- **Client apps.** Each relying party sets `Authority = "https://login.example.com/t/acme"`.
- **Signing keys.** With `AddOperationalStorage()`, automatic key management stores keys per space. Avoid `AddSigningCredential`, because it shares one key across all spaces.
- **Cookies.** Cookies are scoped to `Path=/t/acme`. Don't use `__Host-` cookie names; they throw on path-based spaces.
