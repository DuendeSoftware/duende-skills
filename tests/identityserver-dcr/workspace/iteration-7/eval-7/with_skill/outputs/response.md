# Separate DCR host

The DCR (Configuration API) host is a separate ASP.NET Core app that references `Duende.IdentityServer.Configuration`, validates access tokens issued by `https://identity.example.com`, and writes clients into the **same database** IdentityServer reads from.

## DCR host project

```bash
dotnet new web -n DcrHost
dotnet add package Duende.IdentityServer.Configuration
dotnet add package Duende.IdentityServer.Configuration.EntityFramework
dotnet add package Microsoft.AspNetCore.Authentication.JwtBearer
dotnet add package Microsoft.EntityFrameworkCore.SqlServer
```

### DcrHost/Program.cs

```csharp
using Duende.IdentityServer.EntityFramework.DbContexts;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);
var cs = builder.Configuration.GetConnectionString("IdentityServer");

builder.Services.AddIdentityServerConfiguration(opt => { /* options */ })
    .AddClientConfigurationStore();

// Shared configuration DB with IdentityServer
builder.Services.AddConfigurationDbContext<ConfigurationDbContext>(options =>
{
    options.ConfigureDbContext = b => b.UseSqlServer(cs);
});

builder.Services.AddAuthentication("dcr")
    .AddJwtBearer("dcr", options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "IdentityServer.Configuration";
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];
    });

builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("dcr", policy =>
    {
        policy.AddAuthenticationSchemes("dcr");
        policy.RequireAuthenticatedUser();
        policy.RequireClaim("scope", "IdentityServer.Configuration");
    });
});

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapDynamicClientRegistration().RequireAuthorization("dcr");

app.Run();
```

## IdentityServer host changes

- Switch clients to the EF configuration store (`AddConfigurationStore(...)` with the same connection string) instead of `AddInMemoryClients`, so clients registered by the DCR host are visible. Pitfall: if IdentityServer still uses in-memory clients, registrations will never be found.
- Add `new ApiResource("IdentityServer.Configuration") { Scopes = { "IdentityServer.Configuration" } }` so tokens carry the audience the DCR host expects.
- Keep the `dcr.manager` client (client credentials, scope `IdentityServer.Configuration`) as the caller.
- Do **not** call `AddIdentityServerConfiguration()`/`MapDynamicClientRegistration()` in the IdentityServer host anymore.

Optionally, advertise the DCR endpoint in discovery: `options.Discovery.CustomEntries.Add("registration_endpoint", "https://dcr.example.com/connect/dcr");`

## License
The DCR host uses the same license key as IdentityServer (Standard edition or higher); no additional license needed.
