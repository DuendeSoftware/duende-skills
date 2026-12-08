# Shorter access tokens + token cleanup

```csharp
using Duende.IdentityServer.Models;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);
var connectionString = builder.Configuration.GetConnectionString("IdentityServer");

builder.Services.AddIdentityServer()
    .AddInMemoryClients(new List<Client>
    {
        new Client
        {
            ClientId = "web_app",
            ClientName = "Web Application",
            AllowedGrantTypes = GrantTypes.Code,
            ClientSecrets = { new Secret("secret".Sha256()) },
            RedirectUris = { "https://localhost:5002/signin-oidc" },
            PostLogoutRedirectUris = { "https://localhost:5002/signout-callback-oidc" },
            AllowedScopes = { "openid", "profile", "api1" },
            AccessTokenLifetime = 300   // 5 minutes
        },
        new Client
        {
            ClientId = "m2m_client",
            ClientName = "Machine to Machine Client",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret("m2m_secret".Sha256()) },
            AllowedScopes = { "api1" },
            AccessTokenLifetime = 600   // 10 minutes
        },
        new Client
        {
            ClientId = "mobile_app",
            ClientName = "Mobile Application",
            AllowedGrantTypes = GrantTypes.Code,
            RequireClientSecret = false,
            RedirectUris = { "myapp://callback" },
            PostLogoutRedirectUris = { "myapp://signout" },
            AllowedScopes = { "openid", "profile", "api1" },
            RequirePkce = true,
            AccessTokenLifetime = 300   // 5 minutes
        }
    })
    // ... api scopes, api resources, identity resources, test users unchanged ...
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(typeof(Program).Assembly.GetName().Name));

        options.EnableTokenCleanup = true;
        options.TokenCleanupInterval = 1800;      // 30 minutes (seconds)
        options.RemoveConsumedTokens = true;
        options.ConsumedTokenCleanupDelay = 300;  // 5 minutes (seconds)
    });
```

Notes:
- Short access token lifetimes reduce exposure of leaked JWTs (they can't be revoked). Pair them with refresh tokens (`AllowOfflineAccess`) for interactive clients so users aren't re-prompted.
- Remember APIs typically allow ~5 minutes clock skew by default in JwtBearer; consider lowering `TokenValidationParameters.ClockSkew`.
- Token cleanup requires the EF operational store (`Duende.IdentityServer.EntityFramework`) and its migrations.
