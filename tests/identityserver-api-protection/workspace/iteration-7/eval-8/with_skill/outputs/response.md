# Missing: the keyed HybridCache for DPoP replay detection

`ConfigureDPoPTokensForScheme` performs proof replay detection (enabled by default) using a **keyed `HybridCache`** resolved with the key `ServiceProviderKeys.ProofTokenReplayHybridCache`. `AddDistributedMemoryCache()` only registers `IDistributedCache` — it doesn't register that keyed `HybridCache`, so the first DPoP proof fails to resolve it and throws `InvalidOperationException`.

## Fix

```bash
dotnet add package Duende.AspNetCore.Authentication.JwtBearer
```

```csharp
using Duende.AspNetCore.Authentication.JwtBearer;
using Duende.AspNetCore.Authentication.JwtBearer.DPoP;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers();

builder.Services.AddAuthentication("token")
    .AddJwtBearer("token", options =>
    {
        options.Authority = builder.Configuration["IdentityServer:Authority"];
        options.Audience = "api1";
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];
    });

// On IServiceCollection, scheme name must match
builder.Services.ConfigureDPoPTokensForScheme("token");

// ✅ The missing piece
builder.Services.AddKeyedHybridCache(ServiceProviderKeys.ProofTokenReplayHybridCache);

// Optional L2 for HybridCache. In-memory is fine for one instance;
// use Redis (etc.) when running multiple instances so replays are caught across nodes.
builder.Services.AddDistributedMemoryCache();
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

## Notes

- `AddDistributedMemoryCache` isn't wrong — `HybridCache` uses a registered `IDistributedCache` as its L2 — it's just not sufficient on its own. For multi-instance deployments swap it for a real distributed cache.
- Disabling replay detection (`EnableReplayDetection = false`) would also avoid the exception, but weakens security — don't.
- If you use `ProofTokenExpirationMode.Nonce`/`Both`, share Data Protection keys across instances too.
