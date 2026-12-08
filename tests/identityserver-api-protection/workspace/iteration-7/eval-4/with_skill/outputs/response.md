# Scope-based authorization (with space-delimited scope support)

## Program.cs

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Authentication;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers();

builder.Services.AddAuthentication("Bearer")
    .AddJwtBearer("Bearer", options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "api1";
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];
    });

// Normalize "scope": "api1.read api1.write" into individual scope claims
builder.Services.AddTransient<IClaimsTransformation, ScopeClaimsTransformation>();

builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("read", policy =>
    {
        policy.RequireAuthenticatedUser();
        policy.RequireClaim("scope", "api1.read");
    });

    options.AddPolicy("write", policy =>
    {
        policy.RequireAuthenticatedUser();
        policy.RequireClaim("scope", "api1.write");
    });
});

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseAuthorization();

app.MapControllers();

app.MapGet("/data", () => Results.Ok(new { message = "Protected data" }))
    .RequireAuthorization("read");

app.MapPost("/data", (DataModel model) => Results.Created($"/data/{model.Id}", model))
    .RequireAuthorization("write");

app.MapDelete("/data/{id}", (int id) => Results.NoContent())
    .RequireAuthorization("write");

app.Run();

public record DataModel(int Id, string Name, string Description);
```

## ScopeClaimsTransformation.cs

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Authentication;

public class ScopeClaimsTransformation : IClaimsTransformation
{
    public Task<ClaimsPrincipal> TransformAsync(ClaimsPrincipal principal)
    {
        if (principal.Identity is not ClaimsIdentity identity)
            return Task.FromResult(principal);

        // Copy to list because we modify the collection
        foreach (var scopeClaim in identity.FindAll("scope").ToList())
        {
            if (!scopeClaim.Value.Contains(' ')) continue;

            identity.RemoveClaim(scopeClaim);
            foreach (var scope in scopeClaim.Value.Split(' ', StringSplitOptions.RemoveEmptyEntries))
            {
                identity.AddClaim(new Claim("scope", scope, scopeClaim.ValueType, scopeClaim.Issuer));
            }
        }

        return Task.FromResult(principal);
    }
}
```

## Why

IdentityServer's `EmitScopesAsSpaceDelimitedStringInJwt` option controls the format:

| Setting | `scope` claim |
|---|---|
| `false` (default) | JSON array → multiple `scope` claims |
| `true` | `"api1.read api1.write"` → one claim |

`RequireClaim("scope", "api1.read")` does an exact value match, so with the space-delimited form it fails silently (403). The `IClaimsTransformation` splits it so policies work for both formats. The transformation is idempotent (a split value no longer contains spaces), which matters since it may run more than once per request.

IdentityServer side: `new ApiResource("api1") { Scopes = { "api1.read", "api1.write" } }` plus matching `ApiScope`s and client `AllowedScopes`.
