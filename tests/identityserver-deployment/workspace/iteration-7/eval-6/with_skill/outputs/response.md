# Distributed caching for multi-instance IdentityServer

## Why your external OIDC logins fail intermittently
Two things usually cause this in multi-instance setups:

1. **Server-side OIDC state stored in a per-instance cache.** If you use IdentityServer's OIDC state data formatter (`AddOidcStateDataFormatterCache`), the `state` for external providers is stored in `IDistributedCache` instead of the URL. The default `IDistributedCache` is **in-memory**, so it's per instance. Instance A stores the state, the provider's callback lands on instance B, B can't find it, and the login fails.
2. **Data Protection keys not shared.** Even without the state cache, `state` and the correlation/nonce cookies are protected with Data Protection. If instances don't share keys, the callback can't be unprotected (`Unprotect ticket failed`, `Correlation failed`).

## Features that need a real `IDistributedCache`
| Feature | Why |
|---|---|
| OIDC state data formatter | Keeps external provider state server-side instead of in the URL |
| JWT replay cache | Prevents replay of client assertion JWTs (private_key_jwt) across instances |
| Device flow throttling | Rate-limits polling across instances |
| Authorization parameter store | Stores PAR request data |

## Setup
```xml
<PackageReference Include="Microsoft.Extensions.Caching.StackExchangeRedis" Version="10.0.0" />
```

```csharp
builder.Services.AddStackExchangeRedisCache(options =>
{
    options.Configuration = builder.Configuration.GetConnectionString("Redis");
    options.InstanceName = "idsrv:";
});

builder.Services.AddDataProtection()
    .PersistKeysToStackExchangeRedis(ConnectionMultiplexer.Connect(builder.Configuration.GetConnectionString("Redis")!),
                                     "DataProtection-Keys")   // Redis needs RDB/AOF persistence!
    .SetApplicationName("MyCompany.IdentityServer");

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    // store external OIDC state in the (shared) distributed cache
    .AddOidcStateDataFormatterCache("oidc-external");   // scheme names of your external providers

builder.Services.AddAuthentication()
    .AddOpenIdConnect("oidc-external", "External IdP", options =>
    {
        options.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        options.Authority = "https://external-idp.example.com";
        options.ClientId = "...";
        options.ResponseType = "code";
    });
```

A SQL Server distributed cache (`AddDistributedSqlServerCache`) also works if you'd rather not run Redis.

## Other shared state for multiple instances
- **Operational store** (codes, refresh tokens, consent, signing keys): use EF `AddOperationalStore` or another shared store. The in-memory grant store is per instance and also causes intermittent `invalid_grant`.
- **Signing keys**: a shared `ISigningKeyStore`, not the per-instance file system.
- **Data Protection**: shared, durable, with the same `SetApplicationName`.
- **ForwardedHeaders** if you're behind a proxy, so redirect URIs and cookies use https and the `Secure` flag. Otherwise `SameSite=None` correlation cookies are dropped, which is another source of intermittent external-login failures.

Sticky sessions can hide these problems, but they come back on failover and scale events. Share the state instead.
