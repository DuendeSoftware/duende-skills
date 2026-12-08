# Shorter access token lifetimes + token cleanup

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
            AccessTokenLifetime = 300          // 5 minutes
        },
        new Client
        {
            ClientId = "m2m_client",
            ClientName = "Machine to Machine Client",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret("m2m_secret".Sha256()) },
            AllowedScopes = { "api1" },
            AccessTokenLifetime = 600          // 10 minutes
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
            AccessTokenLifetime = 300          // 5 minutes
        }
    })
    .AddInMemoryApiScopes(/* unchanged */)
    .AddInMemoryApiResources(/* unchanged */)
    .AddInMemoryIdentityResources(/* unchanged */)
    .AddTestUsers(/* unchanged */)
    .AddOperationalStore(options => // IdentityServer 8.1+: AddEntityFrameworkOperationalStore
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(typeof(Program).Assembly.FullName));

        options.EnableTokenCleanup = true;
        options.TokenCleanupInterval = 1800;     // every 30 minutes (seconds)
        options.RemoveConsumedTokens = true;     // also remove consumed tokens
        options.ConsumedTokenCleanupDelay = 300; // 5 minutes after consumption
    });
```

Requires `Duende.IdentityServer.EntityFramework` and a DB provider package, plus migrations for the `PersistedGrantDbContext`.

Notes:
- Default `AccessTokenLifetime` is 3600s; JWTs can't be revoked, so 5–15 minutes limits exposure.
- With short lifetimes, interactive clients (`web_app`, `mobile_app`) should use refresh tokens (`AllowOfflineAccess = true` + `offline_access` scope) to avoid frequent logins. `m2m_client` just requests a new token via client credentials.
- Allow for clock skew on APIs (default 5 min in JwtBearer); consider lowering `ClockSkew` so the 5-minute lifetime is meaningful.
