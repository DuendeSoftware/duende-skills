# BFF server-side sessions on EF Core and SQL Server

Packages:

```xml
<PackageReference Include="Duende.BFF.EntityFramework" Version="4.0.0" />
<PackageReference Include="Microsoft.EntityFrameworkCore.SqlServer" Version="10.0.0" />
<PackageReference Include="Microsoft.EntityFrameworkCore.Design" Version="10.0.0" />
```

`appsettings.json`:

```json
"ConnectionStrings": {
  "BffSessions": "Server=.;Database=BffSessions;Trusted_Connection=True;TrustServerCertificate=True"
}
```

`Program.cs`:

```csharp
using Duende.Bff;
using Duende.Bff.EntityFramework;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);
var oidc = builder.Configuration.GetSection("Oidc");
var cs = builder.Configuration.GetConnectionString("BffSessions");
var migrationsAssembly = typeof(Program).Assembly.GetName().Name;

builder.Services.AddBff(options =>
    {
        options.EnableSessionCleanup = true;
        options.SessionCleanupInterval = TimeSpan.FromMinutes(10);
    })
    .ConfigureOpenIdConnect(o =>
    {
        o.Authority = oidc["Authority"];
        o.ClientId = oidc["ClientId"];
        o.ClientSecret = oidc["ClientSecret"];
        o.ResponseType = "code";
        o.SaveTokens = true;
        o.GetClaimsFromUserInfoEndpoint = true;
        o.MapInboundClaims = false;
        o.Scope.Add("offline_access");
    })
    .AddEntityFrameworkServerSideSessions(options =>
        options.UseSqlServer(cs, sql => sql.MigrationsAssembly(migrationsAssembly)));

builder.Services.AddAuthorization();

// For multiple instances, also persist Data Protection keys to shared storage.
// builder.Services.AddDataProtection().SetApplicationName("bff").PersistKeysToDbContext<...>();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.MapGet("/", () => "Hello World");

app.Run();
```

## Create the schema

```bash
dotnet ef migrations add InitialBffSessions -c SessionDbContext -o Migrations/BffSessions
dotnet ef database update -c SessionDbContext
```

You can also apply it at startup in development:

```csharp
using (var scope = app.Services.CreateScope())
    scope.ServiceProvider.GetRequiredService<SessionDbContext>().Database.Migrate();
```

## Notes
- **What's stored:** the session store holds the whole authentication ticket, tokens included. The cookie only carries a session ID.
- **Cleanup:** the cleanup runs as a hosted background service that deletes expired sessions every 10 minutes.
- **Multiple instances:** if more than one instance runs, they all need the same DB and the same Data Protection keys.
