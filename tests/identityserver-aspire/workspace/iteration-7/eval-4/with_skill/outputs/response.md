# Running 3 IdentityServer replicas in Aspire

## AppHost

```csharp
var builder = DistributedApplication.CreateBuilder(args);

var sqlServer = builder.AddSqlServer("sql");
var identityDb = sqlServer.AddDatabase("identitydb");
var redis = builder.AddRedis("cache");   // Aspire.Hosting.Redis

var identityServer = builder.AddProject<Projects.IdentityServer>("identity-server")
    .WithReference(identityDb)
    .WithReference(redis)
    .WaitFor(sqlServer)
    .WaitFor(redis)
    .WithReplicas(3);

var api = builder.AddProject<Projects.WeatherApi>("weather-api")
    .WithReference(identityServer)
    .WaitFor(identityServer)
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"));

var webApp = builder.AddProject<Projects.WebApp>("web-app")
    .WithReference(identityServer)
    .WaitFor(identityServer)
    .WithReference(api)
    .WithEnvironment("Authentication__Authority", identityServer.GetEndpoint("https"));

builder.Build().Run();
```

Add `<PackageReference Include="Aspire.Hosting.Redis" Version="9.5.0" />` to the AppHost.

## Shared state — required before `WithReplicas`

Requests are load-balanced across instances, so anything one instance writes must be readable by the others:

1. **Signing keys** – all replicas must sign/publish the same keys. With automatic key management use a shared `ISigningKeyStore` (the EF operational store does this). File-system keys (default `~/keys`) per instance → tokens fail validation depending on which replica served JWKS.
2. **ASP.NET Core Data Protection keys** – shared and with the same application name, otherwise auth cookies, state and protected keys from one instance can't be decrypted by another.
3. **Operational store** – persisted grants (codes, refresh tokens, reference tokens), device codes, server-side sessions in the shared database, not in memory.
4. **Distributed cache** – needed for the OIDC state data formatter, JWT replay cache, PAR, and the caching layer; use Redis instead of an in-memory cache.
5. Configuration store should also be the database (or identical in-memory config on every replica).

## IdentityServer `Program.cs`

```csharp
var cs = builder.Configuration.GetConnectionString("identitydb");

builder.Services.AddDataProtection()
    .SetApplicationName("identity-server")
    .PersistKeysToDbContext<DataProtectionKeysContext>(); // or PersistKeysToStackExchangeRedis
    // .ProtectKeysWith...(certificate) in production

builder.AddRedisDistributedCache("cache");  // Aspire.StackExchange.Redis.DistributedCaching

builder.Services.AddIdentityServer()
    .AddConfigurationStore(o => o.ConfigureDbContext = b => b.UseSqlServer(cs))
    .AddOperationalStore(o =>
    {
        o.ConfigureDbContext = b => b.UseSqlServer(cs);
        o.EnableTokenCleanup = true;   // runs on each node; safe but consider one node
    });
    // operational store also provides the shared ISigningKeyStore

builder.Services.AddHealthChecks();
app.MapHealthChecks("/health");
```

Also make migrations run once (a dedicated migration runner that IdentityServer waits for), not concurrently from 3 replicas.

> Don't use `.WithReplicas(n)` with in-memory stores or file-based keys — you'll get token validation failures, lost sessions and cookie decryption errors.
