# Use Spaces, not Multi-Issuer

You need **IdentityServer Spaces**, part of the licensed Multi-Tenancy add-on (IdentityServer 8.1+).

| | Multi-Issuer | Tenant hint (`acr_values=tenant:x`) | Spaces |
|---|---|---|---|
| What it does | `iss` changes with the host | The client sends a login hint | Each tenant gets its own configuration and operational data |
| Data isolation | **None**. Clients and grants are shared | None | **Yes**. Each tenant has its own clients, resources, grants, sessions and issuer |
| Who picks the tenant | Request host | The client (untrusted) | The server, from origin/path match patterns |

Multi-Issuer only changes the issuer. Every tenant still shares the same clients and grants. The `tenant:` hint is an untrusted value the client supplies. Spaces give each tenant its own data in a Duende Storage pool, in the same database and the same process.

## Program.cs changes

```bash
dotnet add package Duende.IdentityServer
dotnet add package Duende.Storage.Sqlite   # or SqlServer/PostgreSQL adapter
```

```csharp
using System.Net;
using Duende.IdentityServer.Models;
using Microsoft.AspNetCore.HttpOverrides;

var builder = WebApplication.CreateBuilder(args);
var cs = builder.Configuration.GetConnectionString("Storage");

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
    // Do NOT set options.IssuerUri: each space derives its own issuer
})
    .AddServerSideSessions()
    .AddStorage(s => s.AddSqlite(o => o.ConnectionString = cs))
    .AddConfigurationStorage()   // replaces AddInMemoryClients/... (per-space data)
    .AddOperationalStorage()     // per-space grants + per-space signing keys
    .AddSpaces(o =>
    {
        o.SpacePathPrefix = "/t";
        o.FallbackToDefault = false; // unknown tenant => 404
    });

builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedHost | ForwardedHeaders.XForwardedProto;
    o.KnownProxies.Add(IPAddress.Parse("203.0.113.42"));
});
builder.Services.AddRazorPages();

var app = builder.Build();

app.UseForwardedHeaders();
app.UseStaticFiles();
app.UseSpaceResolution();   // before routing and before UseIdentityServer
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapRazorPages();
app.Run();
```

Create each customer once, from a trusted provisioning process. Check whether the space already exists before you create it:

```csharp
var admin = app.Services.GetRequiredService<ISpaceAdmin>();
var existing = await admin.QueryAsync(
    QueryRequest.Create<SpaceFilter, SpaceSortField>(new SpaceFilter { Name = "Acme" }), ct);
if (!existing.Results.Any(s => s.Name == "Acme"))
{
    var r = await admin.CreateAsync(new CreateSpace
    {
        Name = "Acme",
        MatchPatterns = [ new SpaceMatchPattern { Origin = "https://acme.example.com" } ]
        // or: Origin = "https://login.example.com", Path = "/acme"  => /t/acme
    }, ct);
    if (!r.IsSuccess) throw new InvalidOperationException(r.Errors.ToString());
}
```

After that, seed each customer's clients into its own space. Run the seeding code inside that space with `ISpaceContextAccessor.SetSpace(...)`. Each client app then uses its space URL as the authority, for example `https://acme.example.com` or `https://login.example.com/t/acme`. A client cannot pick a space through `acr_values`.

## Things to check yourself

Spaces do not isolate everything. Check these separately:

- **Signing keys.** Static or developer signing credentials are shared across spaces. Use automatic key management with `AddOperationalStorage()` to get keys per space.
- **Other shared services.** External caches, telemetry, rate limits, email delivery, and user databases that don't use `IStorageFactory` are not split per space.
- **Forwarded headers.** Only trust them from known proxies.
- **Lowercase match patterns.** Origins and paths in match patterns must be lowercase.

If you only need a different `iss` per host and the data can be shared, Multi-Issuer is enough. For SaaS customer isolation, use Spaces.
