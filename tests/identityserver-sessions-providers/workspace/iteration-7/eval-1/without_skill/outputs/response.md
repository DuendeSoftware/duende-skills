# Server-side sessions with EF Core (SQL Server)

Server-side sessions keep the authentication ticket in a database and put only a session ID in the cookie. `AddServerSideSessions()` alone falls back to an in-memory store, which you shouldn't use in production. Instead, register the EF Core **operational store**. It includes the `ServerSideSessions` table and the EF-backed `IServerSideSessionStore`.

## Program.cs (relevant changes)

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.EntityFramework.DbContexts;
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
        // Use the user's "name" claim as the display name in the session index
        options.ServerSideSessions.UserDisplayNameClaimType = "name";

        // Remove expired sessions in the background
        options.ServerSideSessions.RemoveExpiredSessions = true;
        options.ServerSideSessions.RemoveExpiredSessionsFrequency = TimeSpan.FromMinutes(10);
    })
    .AddInMemoryIdentityResources(/* ...unchanged... */)
    .AddInMemoryApiScopes(/* ...unchanged... */)
    .AddInMemoryClients(/* ...unchanged... */)
    // EF Core operational store: persisted grants, keys, device codes, server-side sessions
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b =>
            b.UseSqlServer(connectionString, sql => sql.MigrationsAssembly(migrationsAssembly));
        options.EnableTokenCleanup = true;
    })
    // Enable server-side sessions. The EF store registered above is used.
    .AddServerSideSessions();

// ... external providers, Razor Pages, middleware unchanged ...
```

You could also register the EF store explicitly:

```csharp
.AddServerSideSessions<Duende.IdentityServer.EntityFramework.Stores.ServerSideSessionStore>();
```

## Database migration

```bash
dotnet tool install --global dotnet-ef
dotnet add package Microsoft.EntityFrameworkCore.Design
dotnet ef migrations add InitialOperational -c PersistedGrantDbContext -o Data/Migrations/Operational
dotnet ef database update -c PersistedGrantDbContext
```

You can also apply migrations at startup, for example `app.Services.CreateScope()` followed by `GetRequiredService<PersistedGrantDbContext>().Database.Migrate()`. In production, a deployment pipeline step is usually the better place.

## Notes
- The session record stores the serialized (data-protected) ticket. Share data protection keys between instances, for example with `PersistKeysToDbContext` or a shared store, or other nodes can't read the sessions.
- The `name` claim must actually be issued in the sign-in principal. If it's missing, `DisplayName` stays null.
- Production tip: with sessions on the server, you can query them and revoke them through `ISessionManagementService`.
