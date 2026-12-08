# Enriching the API's ClaimsPrincipal with local roles

Use ASP.NET Core's `IClaimsTransformation`. It runs after authentication on each request that calls `AuthenticateAsync`, so the roles live only in the API process, never in the token.

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Authentication;

public class LocalRolesClaimsTransformation(IRoleRepository roles, IMemoryCache cache) : IClaimsTransformation
{
    private const string Marker = "local_roles_loaded";

    public async Task<ClaimsPrincipal> TransformAsync(ClaimsPrincipal principal)
    {
        if (principal.Identity?.IsAuthenticated != true) return principal;
        // May be called multiple times per request — be idempotent
        if (principal.HasClaim(c => c.Type == Marker)) return principal;

        var sub = principal.FindFirst("sub")?.Value;
        if (sub is null) return principal;

        var userRoles = await cache.GetOrCreateAsync($"roles:{sub}", e =>
        {
            e.AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(5);
            return roles.GetRolesAsync(sub);
        }) ?? [];

        // Don't mutate the incoming principal; add a separate identity
        var id = new ClaimsIdentity(authenticationType: "local", nameType: "name", roleType: "role");
        id.AddClaim(new Claim(Marker, "true"));
        foreach (var r in userRoles) id.AddClaim(new Claim("role", r));

        var clone = principal.Clone();
        clone.AddIdentity(id);
        return clone;
    }
}
```
Register:
```csharp
builder.Services.AddMemoryCache();
builder.Services.AddScoped<IRoleRepository, SqlRoleRepository>();
builder.Services.AddTransient<IClaimsTransformation, LocalRolesClaimsTransformation>();

builder.Services.AddAuthentication("Bearer").AddJwtBearer(o =>
{
    o.Authority = "https://localhost:5001";
    o.Audience = "api1";
    o.MapInboundClaims = false;
    o.TokenValidationParameters.RoleClaimType = "role";
    o.TokenValidationParameters.NameClaimType = "name";
});
```
Then `[Authorize(Roles = "admin")]` or policies with `RequireRole` work.

Notes:
- Make the role claim type consistent (`role`) with `RoleClaimType`, otherwise `IsInRole` won't see them (`IsInRole` checks each identity's own `RoleClaimType`).
- Cache lookups; transformation runs per request.
- Alternative: `JwtBearerEvents.OnTokenValidated` adding an identity — runs once per authentication; or skip claims entirely and use authorization handlers that query the DB (often better for fine-grained permissions).
