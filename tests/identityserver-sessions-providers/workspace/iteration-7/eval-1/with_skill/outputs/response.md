# Enabling durable server-side sessions (EF Core + SQL Server)

Server-side sessions need the Standard, Advanced or Custom Edition (or legacy Business/Enterprise). Calling `AddServerSideSessions()` alone keeps sessions **in memory**, so they're lost when the app restarts. To make them durable, add the EF Core **operational store**, which already implements `IServerSideSessionStore`.

## Program.cs

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;
using Serilog;

var builder = WebApplication.CreateBuilder(args);

builder.Host.UseSerilog((ctx, lc) => lc
    .WriteTo.Console()
    .ReadFrom.Configuration(ctx.Configuration));

var connectionString = builder.Configuration.GetConnectionString("IdentityServer");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddIdentityServer(options =>
    {
        // Null by default (PII). Opt in to storing the 'name' claim as the display name index.
        options.ServerSideSessions.UserDisplayNameClaimType = "name";
    })
    .AddInMemoryIdentityResources(/* unchanged */ new List<IdentityResource>
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile(),
        new IdentityResources.Email()
    })
    .AddInMemoryApiScopes(/* unchanged */ new List<ApiScope> { /* ... */ })
    .AddInMemoryClients(/* unchanged */ new List<Client> { /* ... */ })
    // Durable session store: EF Core operational store (includes ServerSideSessions table)
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString,
                sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    // Must come after any custom IRefreshTokenService registration
    .AddServerSideSessions();

// ... authentication, Razor Pages, pipeline unchanged
```

`Duende.IdentityServer.EntityFramework` and `Microsoft.EntityFrameworkCore.SqlServer` are already in the csproj. To create migrations, you also need `Microsoft.EntityFrameworkCore.Design`.

## Database migration

```bash
dotnet ef migrations add InitialPersistedGrant -c PersistedGrantDbContext -o Migrations/PersistedGrantDb
dotnet ef database update -c PersistedGrantDbContext
```

On IdentityServer 8.1 and later, the `ServerSideSessions` table also needs the `Version` column, which is used for optimistic concurrency. Add a migration when you upgrade. Without it, reading and deleting sessions fails and new sign-ins don't save a session. 8.1 also doesn't support a rolling upgrade, so upgrade all instances together.

## Production checklist
- **Data Protection**: session tickets are protected with ASP.NET Core Data Protection. Store the keys in a shared, persistent place (database, Redis or blob storage) so every instance can read them.
- **Cleanup**: the expired-session cleanup job runs by default (`RemoveExpiredSessions = true`, every 10 minutes, batches of 100). Its first run is randomised by default (`FuzzExpiredSessionRemovalStart`).
- **Session lifetime** comes from `options.Authentication.CookieLifetime` (default 10 hours). If you use ASP.NET Identity, it comes from `ConfigureApplicationCookie` instead.
- The display name, subject id (`sub`) and session id (`sid`) can then be queried through `ISessionManagementService`.
