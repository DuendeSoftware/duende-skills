# Production server-side sessions with EF Core + SQL Server

Packages:
```bash
dotnet add package Duende.BFF.EntityFramework
dotnet add package Microsoft.EntityFrameworkCore.SqlServer
dotnet add package Microsoft.EntityFrameworkCore.Design
```

`Program.cs`:
```csharp
using Duende.Bff;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("BffSessions");

builder.Services.AddBff(options =>
    {
        options.SessionCleanupInterval = TimeSpan.FromMinutes(10); // default is 10 min, set explicitly
    })
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = builder.Configuration["Oidc:Authority"];
        options.ClientId = builder.Configuration["Oidc:ClientId"];
        options.ClientSecret = builder.Configuration["Oidc:ClientSecret"];
        options.ResponseType = "code";
        options.ResponseMode = "query";
        options.SaveTokens = true;
        options.GetClaimsFromUserInfoEndpoint = true;
        options.MapInboundClaims = false;
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access");
    })
    .AddEntityFrameworkServerSideSessions(options =>
    {
        options.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(typeof(Program).Assembly.GetName().Name));
    })
    .AddSessionCleanupBackgroundProcess(); // v4: replaces EnableSessionCleanup

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.Run();
```

`appsettings.json`:
```json
"ConnectionStrings": {
  "BffSessions": "Server=...;Database=BffSessions;Trusted_Connection=True;TrustServerCertificate=True"
}
```

Create the schema:
```bash
dotnet ef migrations add UserSessions -o Migrations -c SessionDbContext
dotnet ef database update -c SessionDbContext
```

Notes:
- With server-side sessions the cookie holds only a session id; tokens (incl. refresh tokens) live in SQL Server.
- v4 removed `EnableSessionCleanup`; use `.AddSessionCleanupBackgroundProcess()`.
- In a multi-instance deployment, also configure a shared Data Protection key ring.
- Schema-changing upgrades don't support rolling upgrades; upgrade all instances together.
