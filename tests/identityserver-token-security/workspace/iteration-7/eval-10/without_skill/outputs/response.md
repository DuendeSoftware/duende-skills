# API: DPoP with nonces, replay detection, ES256 only, 3 instances

Note: the file shown is the IdentityServer host; the API is a separate project.

## Packages
```xml
<PackageReference Include="Microsoft.AspNetCore.Authentication.JwtBearer" Version="10.0.0" />
<PackageReference Include="Duende.AspNetCore.Authentication.JwtBearer" Version="*" />
<PackageReference Include="Microsoft.Extensions.Caching.StackExchangeRedis" Version="10.0.0" />
```

## Program.cs (API)
```csharp
using Duende.AspNetCore.Authentication.JwtBearer.DPoP;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication("token")
    .AddJwtBearer("token", o =>
    {
        o.Authority = "https://identity.example.com";
        o.Audience = "api1";
        o.MapInboundClaims = false;
        o.TokenValidationParameters.ValidTypes = ["at+jwt"];
    });

builder.Services.ConfigureDPoPTokensForScheme("token", dpop =>
{
    dpop.TokenMode = DPoPMode.DPoPOnly;
    dpop.ValidationMode = ExpirationValidationMode.Nonce;   // server-issued nonces
    dpop.ProofTokenValidityDuration = TimeSpan.FromSeconds(30);
    dpop.ServerClockSkew = TimeSpan.FromSeconds(10);
    dpop.SupportedDPoPSigningAlgorithms = ["ES256"];
});

// Shared replay cache across all 3 instances
builder.Services.AddStackExchangeRedisCache(o =>
{
    o.Configuration = builder.Configuration.GetConnectionString("Redis");
    o.InstanceName = "dpop-replay:";
});

// Shared Data Protection keys: nonces are protected with Data Protection,
// so every instance must be able to validate nonces issued by any other.
builder.Services.AddDataProtection()
    .SetApplicationName("my-api")
    .PersistKeysToStackExchangeRedis(
        StackExchange.Redis.ConnectionMultiplexer.Connect(builder.Configuration.GetConnectionString("Redis")!),
        "DataProtection-Keys");
    // .ProtectKeysWith...(cert / Key Vault) in production

builder.Services.AddAuthorization();

var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();
app.MapGet("/data", () => "ok").RequireAuthorization();
app.Run();
```
(Package for key persistence: `Microsoft.AspNetCore.DataProtection.StackExchangeRedis`.)

## Why each piece
- **Nonces**: on the first call the API answers 401 `use_dpop_nonce` with a `DPoP-Nonce` header; the client retries with the nonce inside the proof. This limits pre-generated proofs. Nonces are stateless (Data Protection–encrypted timestamps), so **all instances need the same key ring** — otherwise a nonce from instance A fails on instance B.
- **Replay detection**: each proof's `jti` is stored in `IDistributedCache` for its lifetime. An in-memory cache would let an attacker replay the same proof against another instance, so use Redis (or SQL) shared cache.
- **ES256 only**: rejects RS/PS/HS proofs. Make sure clients generate P-256 keys.
- **Clock**: keep instance clocks NTP-synced; skew settings are small.
- Sticky sessions are not required once DP keys and cache are shared.

Also make IdentityServer require DPoP for the clients (`RequireDPoP = true`) and optionally restrict `options.DPoP` algorithms there too.
