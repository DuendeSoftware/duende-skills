```csharp
var builder = DistributedApplication.CreateBuilder(args);

var sql = builder.AddSqlServer("sql").WithLifetime(ContainerLifetime.Persistent);
var identityDb = sql.AddDatabase("identityserverdb");
var redis = builder.AddRedis("cache"); // Aspire.Hosting.Redis – optional distributed cache

var identityServer = builder.AddProject<Projects.IdentityServer>("identityserver")
    .WithReference(identityDb).WaitFor(identityDb)
    .WithReference(redis).WaitFor(redis)
    .WithReplicas(3);

var api = builder.AddProject<Projects.WeatherApi>("weatherapi")
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"))
    .WaitFor(identityServer);

builder.AddProject<Projects.WebApp>("webapp")
    .WithReference(api)
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"))
    .WaitFor(identityServer);

builder.Build().Run();
```
Aspire puts a proxy in front of the replicas and load-balances, so any request can hit any instance. All instances must therefore share state:

1. **Data Protection keys** – shared key ring and same application name, otherwise cookies, state, and protected grants created by one replica can't be read by another:
   ```csharp
   builder.Services.AddDataProtection()
       .SetApplicationName("IdentityServer")
       .PersistKeysToDbContext<DataProtectionKeysContext>(); // or Redis / blob storage
   ```
2. **Signing keys** – with automatic key management, keys are stored via `ISigningKeyStore`; use the EF operational store (`AddOperationalStore`) so all replicas share them (they're also encrypted with Data Protection, hence #1). If using static keys, load the same certificate everywhere.
3. **Operational store (persisted grants)** – authorization codes, refresh tokens, reference tokens, consent, device codes, server-side sessions must be in the shared DB (`AddOperationalStore`), not in-memory.
4. **Configuration store** – clients/resources from the shared DB (`AddConfigurationStore`) or identical config on each replica.
5. **Distributed cache** – for things like the authorize-request/PAR, JWT replay cache, and caching of store data, use `AddStackExchangeRedisCache` (`builder.AddRedisDistributedCache("cache")`) rather than in-memory.
6. **Consistent issuer** – set `options.IssuerUri` (or ensure same public host) so tokens from every replica have the same `iss`.
7. **Migrations** – run them once (migration project or one-time step), not concurrently in all 3 replicas at startup.
8. Server-side sessions, if enabled, also go into the shared operational store.

Also forward headers correctly if behind a proxy (`UseForwardedHeaders`).
