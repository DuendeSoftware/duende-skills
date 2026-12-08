# API: DPoP validation with nonces, replay detection, ES256 only, 3 instances

## Packages

```bash
dotnet add package Duende.AspNetCore.Authentication.JwtBearer
dotnet add package Microsoft.Extensions.Caching.Hybrid
dotnet add package Microsoft.Extensions.Caching.StackExchangeRedis
dotnet add package Microsoft.AspNetCore.DataProtection.StackExchangeRedis
```

## API Program.cs

```csharp
using Duende.AspNetCore.Authentication.JwtBearer.DPoP;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.IdentityModel.Tokens;
using StackExchange.Redis;

var builder = WebApplication.CreateBuilder(args);
var redisConn = builder.Configuration.GetConnectionString("redis")!;
var redis = ConnectionMultiplexer.Connect(redisConn);

builder.Services.AddAuthentication("token")
    .AddJwtBearer("token", options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "api1";                       // or ValidateAudience = false for scope-based
        options.MapInboundClaims = false;
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];
    });

builder.Services.ConfigureDPoPTokensForScheme("token", dpop =>
{
    dpop.AllowBearerTokens = false;                              // DPoP only

    // Server-issued nonces: 401 + error=use_dpop_nonce + DPoP-Nonce header, client retries
    dpop.ProofTokenExpirationMode = DPoPProofExpirationMode.Nonce; // or Both (iat + nonce)
    dpop.ProofTokenNonceClockSkew = TimeSpan.FromSeconds(5);       // default
    dpop.ProofTokenLifetime = TimeSpan.FromSeconds(5);             // default

    // Only accept ES256 proofs
    dpop.ProofTokenValidationParameters.ValidAlgorithms = [SecurityAlgorithms.EcdsaSha256];

    // Replay detection: on by default, kept explicit
    dpop.EnableReplayDetection = true;
});

// 1) Replay cache: keyed HybridCache, backed by Redis as L2 so all 3 instances share jti entries
builder.Services.AddStackExchangeRedisCache(o => o.ConnectionMultiplexerFactory = () => Task.FromResult<IConnectionMultiplexer>(redis));
builder.Services.AddKeyedHybridCache(ServiceProviderKeys.ProofTokenReplayHybridCache);

// 2) Nonces are Data Protection-protected: share the key ring + same app name on all instances
builder.Services.AddDataProtection()
    .SetApplicationName("my-api")
    .PersistKeysToStackExchangeRedis(redis, "DataProtection-Keys");
    // .ProtectKeysWithCertificate(cert) in production

builder.Services.AddAuthorization();

var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();
app.MapGet("/data", () => "ok").RequireAuthorization();
app.Run();
```

## Why each piece matters with 3 instances

| Concern | What happens if it's missing |
|---|---|
| **Keyed HybridCache** `ProofTokenReplayHybridCache` | Replay detection is on by default. If the keyed cache isn't registered, proof validation throws an `InvalidOperationException`. |
| **Redis `IDistributedCache` as L2** | HybridCache is in-memory only by default, so a proof replayed to a *different* instance wouldn't be detected. With Redis as L2, the `jti` is seen by all instances (cached for the proof lifetime plus skew). |
| **Shared Data Protection keys** | A nonce issued by instance A couldn't be unprotected by instance B, so clients behind the load balancer would get `use_dpop_nonce` errors in a loop. |
| **`ValidAlgorithms = [ES256]`** | The default allows RS/PS/ES 256/384/512. |

Sticky sessions aren't needed once the cache and the key ring are shared.

## Load balancer / URL notes

- The proof's `htu` must match the URL the API sees. If TLS is terminated at the LB, use `UseForwardedHeaders()` (with `X-Forwarded-Proto` and `Host`) so the API rebuilds `https://api.example.com/...` correctly.
- Let the `DPoP-Nonce` and `WWW-Authenticate` response headers through the LB (expose them via CORS for browser clients).

## Client and IdentityServer

- Clients must sign proofs with **ES256** (EC P-256 JWK). `Duende.AccessTokenManagement` handles nonce retries automatically.
- On IdentityServer, you can align by setting `opt.DPoP.SupportedDPoPSigningAlgorithms = [SecurityAlgorithms.EcdsaSha256]` and `RequireDPoP = true` (optionally `DPoPValidationMode = DPoPTokenExpirationValidationMode.Nonce`) on the clients. DPoP requires the Standard or Advanced edition.
