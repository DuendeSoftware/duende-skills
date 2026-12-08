# Production server-side sessions with EF Core and SQL Server (BFF v4)

## Packages

```
dotnet add package Duende.BFF.EntityFramework
dotnet add package Microsoft.EntityFrameworkCore.SqlServer
dotnet add package Microsoft.EntityFrameworkCore.Design
```

## Program.cs

```csharp
using Duende.Bff;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("BffSessions");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddBff(options =>
    {
        options.SessionCleanupInterval = TimeSpan.FromMinutes(10);
    })
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = builder.Configuration["Oidc:Authority"];
        options.ClientId = builder.Configuration["Oidc:ClientId"];
        options.ClientSecret = builder.Configuration["Oidc:ClientSecret"];
        options.ResponseType = "code";
        options.ResponseMode = "query";
        options.GetClaimsFromUserInfoEndpoint = true;
        options.SaveTokens = true;
        options.MapInboundClaims = false;
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access");
    })
    .ConfigureCookies(o => o.Cookie.SameSite = SameSiteMode.Lax)
    .AddEntityFrameworkServerSideSessions(options =>
    {
        options.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(migrationsAssembly));
    })
    .AddSessionCleanupBackgroundProcess();   // v4: replaces the removed EnableSessionCleanup option

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.MapGet("/", () => "Hello World");

app.Run();
```

## appsettings.json

```json
"ConnectionStrings": {
  "BffSessions": "Server=...;Database=BffSessions;Trusted_Connection=True;TrustServerCertificate=True"
}
```

## Create the schema

```bash
dotnet ef migrations add UserSessions -o Migrations -c SessionDbContext
dotnet ef database update -c SessionDbContext
```

## Notes
- With server-side sessions, the cookie holds only a session ID. Claims, access tokens and refresh tokens live in SQL Server, which keeps the cookie small and lets you revoke sessions from the server.
- `SessionCleanupInterval` defaults to 10 minutes. It's set explicitly above to match your requirement. In v4 the cleanup job only runs if you call `.AddSessionCleanupBackgroundProcess()`.
- If you run more than one instance, also configure a shared Data Protection key ring (for example `PersistKeysToDbContext<...>()`).
- Schema upgrades to the session store don't support rolling upgrades. Upgrade all instances together.
