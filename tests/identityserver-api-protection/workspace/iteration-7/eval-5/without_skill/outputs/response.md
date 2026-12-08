# DPoP validation in the API

Use Duende's DPoP support for JWT bearer:

```bash
dotnet add package Duende.AspNetCore.Authentication.JwtBearer
```

```csharp
using Duende.AspNetCore.Authentication.JwtBearer.DPoP;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers();

builder.Services.AddAuthentication("token")
    .AddJwtBearer("token", options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "api1";
        options.MapInboundClaims = false;
        options.TokenValidationParameters.ValidTypes = new[] { "at+jwt" };
    });

// Enable DPoP for the "token" scheme — scheme name must match
builder.Services.ConfigureDPoPTokensForScheme("token", dpop =>
{
    dpop.TokenMode = DPoPMode.DPoPAndBearer; // or DPoPOnly to reject plain bearer tokens
    dpop.ProofTokenValidityDuration = TimeSpan.FromSeconds(1);
    dpop.ClientClockSkew = TimeSpan.FromMinutes(0);
    dpop.ServerClockSkew = TimeSpan.FromMinutes(5);
});

// Replay detection of proof jti values requires a HybridCache (backed by a distributed cache in multi-instance deployments)
builder.Services.AddHybridCache();
// builder.Services.AddStackExchangeRedisCache(...) for production

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseAuthorization();

app.MapControllers().RequireAuthorization();
app.MapGet("/data", () => Results.Ok(new { message = "Protected" })).RequireAuthorization();
app.MapPost("/data", (DataModel model) => Results.Created($"/data/{model.Id}", model)).RequireAuthorization();
app.MapDelete("/data/{id}", (int id) => Results.NoContent()).RequireAuthorization();

app.Run();

public record DataModel(int Id, string Name, string Description);
```

What gets validated:
- `Authorization: DPoP <token>` scheme plus a `DPoP` proof header.
- Proof signature, `htm`/`htu` match the request, `iat` freshness, `ath` hash of the access token, and `jkt` in the token's `cnf` claim matching the proof key thumbprint.
- `jti` replay detection via the cache.
- Failures return 401 with `WWW-Authenticate: DPoP error=...`; nonces can be enabled with `ValidationMode`/nonce options.

Behind a proxy, configure forwarded headers so `htu` (scheme/host) matches.
