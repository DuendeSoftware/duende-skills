# Validating DPoP proof tokens in your API

## Packages

```bash
dotnet add package Microsoft.AspNetCore.Authentication.JwtBearer
dotnet add package Duende.AspNetCore.Authentication.JwtBearer
# Optional, recommended for multi-instance replay detection (HybridCache L2):
dotnet add package Microsoft.Extensions.Caching.Hybrid
dotnet add package Microsoft.Extensions.Caching.StackExchangeRedis
```

`Duende.AspNetCore.Authentication.JwtBearer` extends the standard JWT bearer handler with DPoP processing.

## API Program.cs

```csharp
using Duende.AspNetCore.Authentication.JwtBearer.DPoP;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication("token")
    .AddJwtBearer("token", options =>
    {
        options.Authority = "https://identity.example.com";
        options.TokenValidationParameters.ValidateAudience = false; // or set options.Audience
        options.MapInboundClaims = false;
        options.TokenValidationParameters.ValidTypes = new[] { "at+jwt" };
    });

// Add DPoP processing and validation to the "token" scheme
builder.Services.ConfigureDPoPTokensForScheme("token", options =>
{
    options.AllowBearerTokens = false;                                   // default: DPoP only
    options.ProofTokenExpirationMode = DPoPProofExpirationMode.IssuedAt; // default
    // options.EnableReplayDetection = true;                             // default
});

// Replay detection (on by default) requires a KEYED HybridCache
builder.Services.AddKeyedHybridCache(ServiceProviderKeys.ProofTokenReplayHybridCache);

// If the API runs on several instances, add a distributed L2 cache:
// builder.Services.AddStackExchangeRedisCache(o => o.Configuration = "...");

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/data", () => "secret").RequireAuthorization();

app.Run();
```

## What gets validated

On each request the library:
- requires the `Authorization: DPoP <token>` scheme (Bearer is rejected unless `AllowBearerTokens = true`)
- validates the access token as usual (issuer, signature, lifetime, `at+jwt` type)
- validates the `DPoP` header proof: `typ` is `dpop+jwt`, the signature uses an allowed algorithm (RS/PS/ES 256/384/512 by default), `htm`/`htu` match the request's method and URL, and `ath` matches the hash of the access token
- checks that the proof key's thumbprint equals the token's `cnf.jkt`
- checks freshness with `iat` (default 5 s lifetime, 25 s clock skew) and/or a server nonce
- detects replay by caching the proof `jti` in the keyed HybridCache

## Gotchas

- If replay detection is on and the keyed HybridCache isn't registered, proof validation throws an `InvalidOperationException`.
- HybridCache is in-memory by default. With several API instances, register an `IDistributedCache` such as Redis so replays are caught across instances.
- If you switch to `Nonce` mode: nonces are protected with Data Protection, so share Data Protection keys across instances.
- The package name is `Duende.AspNetCore.Authentication.JwtBearer`.
- The IdentityServer Program.cs you showed doesn't need to change for this. Optionally set `RequireDPoP = true` on the clients that call this API, so they can only get DPoP-bound tokens.
