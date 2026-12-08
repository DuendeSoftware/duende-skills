# Enriching the API's ClaimsPrincipal with local roles

Use ASP.NET Core's `IClaimsTransformation` in the API. It runs after the JWT bearer handler has validated the token and before authorization. You can add application-specific roles from your local database there without putting them in the token. Don't do this on the IdentityServer side: `IProfileService` changes what goes in the token, which is what you want to avoid.

## Transformation

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Authentication;
using Microsoft.Extensions.Caching.Memory;

public sealed class AppRolesClaimsTransformation : IClaimsTransformation
{
    private const string MarkerType = "app_roles_loaded";
    private readonly IAppRoleRepository _roles;
    private readonly IMemoryCache _cache;

    public AppRolesClaimsTransformation(IAppRoleRepository roles, IMemoryCache cache)
    {
        _roles = roles;
        _cache = cache;
    }

    public async Task<ClaimsPrincipal> TransformAsync(ClaimsPrincipal principal)
    {
        // TransformAsync can run multiple times per request — make it idempotent
        if (principal.HasClaim(c => c.Type == MarkerType))
            return principal;

        var sub = principal.FindFirstValue("sub");   // requires MapInboundClaims = false
        if (sub is null)
            return principal;                         // e.g. client-credentials token

        var roles = await _cache.GetOrCreateAsync($"approles:{sub}", e =>
        {
            e.AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(5);
            return _roles.GetRolesForUserAsync(sub);
        }) ?? [];

        // Don't mutate the existing identity — add a new one
        var identity = new ClaimsIdentity(
            authenticationType: null,   // not an authenticated identity on its own
            nameType: "name",
            roleType: "role");

        identity.AddClaim(new Claim(MarkerType, "true"));
        foreach (var role in roles)
            identity.AddClaim(new Claim("role", role));

        principal.AddIdentity(identity);
        return principal;
    }
}
```

## Registration

```csharp
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "my_api";
        options.MapInboundClaims = false;                 // keep "sub"/"role"
        options.TokenValidationParameters.NameClaimType = "name";
        options.TokenValidationParameters.RoleClaimType = "role";
    });

builder.Services.AddMemoryCache();
builder.Services.AddScoped<IAppRoleRepository, EfAppRoleRepository>();
builder.Services.AddTransient<IClaimsTransformation, AppRolesClaimsTransformation>();

builder.Services.AddAuthorization(o =>
    o.AddPolicy("InvoiceAdmin", p => p.RequireRole("invoice-admin")));
```

`User.IsInRole("invoice-admin")` and `[Authorize(Roles = "invoice-admin")]` check every identity on the principal. For that to work, the role claim type has to match: use `role` on both the token identity and your new identity.

## Notes

- **Don't mutate the existing identity.** Add a new `ClaimsIdentity` rather than calling `((ClaimsIdentity)principal.Identity).AddClaim(...)`. Principals can be reused.
- **Make it idempotent.** `TransformAsync` can run more than once per request, so use a marker claim or check for existing roles.
- **Cache the lookup.** The transformation runs on every request. Cache roles per `sub` with a short TTL.
- **Keep roles out of the token.** This gives you smaller tokens, no stale roles inside a token's lifetime, and keeps the API's own permissions out of the identity provider.
- If you need more structure than flat roles, consider policy-based authorization with an `IAuthorizationHandler` that queries the database directly.
