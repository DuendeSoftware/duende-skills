# Distributed caching for multi-instance IdentityServer

## Why
Several pieces of state are kept per-process by default (`AddDistributedMemoryCache` / in-memory):
- **OIDC external login state**: if you use `AddOpenIdConnect` with large state, or IdentityServer's `AddOidcStateDataFormatterCache()`, the `state` is stored in `IDistributedCache`. With in-memory cache, the callback (`/signin-oidc`) landing on another instance can't find it → "Correlation failed"/"Unable to unprotect the message.State" → **your intermittent external-login failures**.
- Pushed authorization requests (PAR), DPoP nonce/replay cache, JWT client-assertion replay detection, and the authorization-parameter store use `IDistributedCache`.
- Server-side sessions or anything you store via caching.

Also make sure **Data Protection keys are shared** — the correlation cookie and state are protected with them.

## Setup (Redis)
```xml
<PackageReference Include="Microsoft.Extensions.Caching.StackExchangeRedis" Version="10.0.0" />
<PackageReference Include="Microsoft.AspNetCore.DataProtection.StackExchangeRedis" Version="10.0.0" />
```

```csharp
using Microsoft.AspNetCore.DataProtection;
using StackExchange.Redis;

var builder = WebApplication.CreateBuilder(args);
var redis = ConnectionMultiplexer.Connect(builder.Configuration.GetConnectionString("Redis")!);

builder.Services.AddStackExchangeRedisCache(o =>
{
    o.ConnectionMultiplexerFactory = () => Task.FromResult<IConnectionMultiplexer>(redis);
    o.InstanceName = "idsrv:";
});

builder.Services.AddDataProtection()
    .SetApplicationName("identityserver")
    .PersistKeysToStackExchangeRedis(redis, "DataProtection-Keys");

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    // stores external OIDC provider state in IDistributedCache instead of the URL
    .AddOidcStateDataFormatterCache("oidc");

builder.Services.AddAuthentication()
    .AddOpenIdConnect("oidc", "External", o =>
    {
        o.SignInScheme = Duende.IdentityServer.IdentityServerConstants.ExternalCookieAuthenticationScheme;
        o.Authority = "https://external-idp.example.com";
        o.ClientId = "...";
        o.ClientSecret = "...";
        o.ResponseType = "code";
        o.UsePkce = true;
    });

var app = builder.Build();
app.UseIdentityServer();
app.UseAuthorization();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

Other points:
- Use a persistent operational store (EF Core) for persisted grants and signing keys, not in-memory.
- Configuration data cache (`AddConfigurationStoreCache`) is in-memory per instance; that's fine but means changes take up to the cache duration to propagate.
- Don't rely on sticky sessions; they mask but don't fix the problem.
- Make Redis highly available; it's now on the login path.
