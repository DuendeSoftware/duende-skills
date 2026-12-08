# DPoP validation for the API

## Package

```bash
dotnet add package Duende.AspNetCore.Authentication.JwtBearer
```

## Program.cs

```csharp
using Duende.AspNetCore.Authentication.JwtBearer;
using Duende.AspNetCore.Authentication.JwtBearer.DPoP;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers();

builder.Services.AddAuthentication("token")
    .AddJwtBearer("token", options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "api1";
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];
    });

// Called on IServiceCollection — NOT inside the AddJwtBearer lambda
builder.Services.ConfigureDPoPTokensForScheme("token", dpop =>
{
    dpop.AllowBearerTokens = false;                      // require DPoP-bound tokens only
    dpop.ProofTokenExpirationMode = ExpirationMode.IssuedAt; // or Nonce / Both
});

// Replay detection (enabled by default) needs a keyed HybridCache
builder.Services.AddKeyedHybridCache(ServiceProviderKeys.ProofTokenReplayHybridCache);

// Multi-instance: add a distributed L2 cache so replays are detected across nodes
// builder.Services.AddStackExchangeRedisCache(o => o.Configuration = "...");

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseAuthorization();

app.MapControllers().RequireAuthorization();

app.MapGet("/data", () => Results.Ok(new { message = "Protected data" })).RequireAuthorization();
app.MapPost("/data", (DataModel model) => Results.Created($"/data/{model.Id}", model)).RequireAuthorization();
app.MapDelete("/data/{id}", (int id) => Results.NoContent()).RequireAuthorization();

app.Run();

public record DataModel(int Id, string Name, string Description);
```

## What the DPoP handler does

1. Reads the `Authorization: DPoP <token>` scheme and the `DPoP` proof header.
2. Validates the proof JWT (signature with the embedded `jwk`, `typ=dpop+jwt`, `htm`/`htu` match the request method & URL, `iat`/nonce freshness, `ath` = hash of the access token).
3. Checks the access token's `cnf.jkt` equals the thumbprint of the proof key.
4. Rejects replayed proofs (`jti`) using the keyed `HybridCache`.

## Common mistakes

- ❌ `options.ConfigureDPoPTokensForScheme(...)` inside `AddJwtBearer` — wrong place; it's an `IServiceCollection` extension and the scheme name must match (`"token"`).
- ❌ Forgetting `AddKeyedHybridCache(ServiceProviderKeys.ProofTokenReplayHybridCache)` → `InvalidOperationException` on the first proof.
- With `Nonce` mode, share Data Protection keys across instances; clients must retry on `use_dpop_nonce` using the `DPoP-Nonce` response header.
- Keep `ValidTypes = ["at+jwt"]`.

On the IdentityServer side, set `RequireDPoP = true` on the client (or let the client opt in) so tokens carry `cnf.jkt`.
