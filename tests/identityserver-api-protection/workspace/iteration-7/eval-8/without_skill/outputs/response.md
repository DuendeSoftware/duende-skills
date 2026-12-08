# Missing HybridCache registration

The Duende DPoP support for JWT bearer (`ConfigureDPoPTokensForScheme`) uses `HybridCache` to store proof `jti` values for replay detection. `AddDistributedMemoryCache()` only registers `IDistributedCache`; it doesn't register `HybridCache`, so resolving the replay cache throws `InvalidOperationException` on the first DPoP request (no DPoP request = no resolution, which is why it only fails then).

Fix: register HybridCache (it will use the `IDistributedCache` you registered as its L2).

```bash
dotnet add package Microsoft.Extensions.Caching.Hybrid
dotnet add package Duende.AspNetCore.Authentication.JwtBearer
```

```csharp
using Duende.AspNetCore.Authentication.JwtBearer.DPoP;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers();

builder.Services.AddAuthentication("token")
    .AddJwtBearer("token", options =>
    {
        options.Authority = builder.Configuration["IdentityServer:Authority"];
        options.Audience = "api1";
        options.MapInboundClaims = false;
        options.TokenValidationParameters.ValidTypes = new[] { "at+jwt" };
    });

builder.Services.ConfigureDPoPTokensForScheme("token", o =>
{
    o.TokenMode = DPoPMode.DPoPOnly;
});

builder.Services.AddDistributedMemoryCache(); // swap for Redis etc. when running multiple instances
builder.Services.AddHybridCache();            // <-- the missing piece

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

Also check: the scheme name passed to `ConfigureDPoPTokensForScheme` matches the `AddJwtBearer` scheme ("token"). In multi-instance deployments use a shared distributed cache so replays across nodes are detected.
