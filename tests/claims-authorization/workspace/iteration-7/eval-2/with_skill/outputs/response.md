# Why `User.FindFirst("sub")` returns null

The claim is in the token, but the ASP.NET Core JWT bearer handler renames it. Inbound claim mapping (`MapInboundClaims`, on by default) translates short JWT/OIDC claim names into the long Microsoft/WS-Federation names:

| In the JWT | On `HttpContext.User` (default) |
|---|---|
| `sub` | `http://schemas.xmlsoap.org/ws/2005/05/identity/claims/nameidentifier` |
| `name` | `http://schemas.xmlsoap.org/ws/2005/05/identity/claims/name` |
| `email` | `http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress` |
| `role` | `http://schemas.microsoft.com/ws/2008/06/identity/claims/role` |

So `User.FindFirst("sub")` returns null, while `User.FindFirst(ClaimTypes.NameIdentifier)` finds the value. jwt.io shows the raw token, before any mapping.

## The fix: turn off inbound claim mapping

```csharp
using Duende.IdentityModel; // JwtClaimTypes

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "my_api";

        options.MapInboundClaims = false;   // keep "sub", "role", "name" as-is

        // Make User.Identity.Name and [Authorize(Roles=...)] use the short names
        options.TokenValidationParameters.NameClaimType = JwtClaimTypes.Name;
        options.TokenValidationParameters.RoleClaimType = JwtClaimTypes.Role;
    });
```

Then:

```csharp
var sub = User.FindFirst(JwtClaimTypes.Subject)?.Value;   // "sub"
// or
var sub = User.FindFirstValue("sub");
```

## Notes

- Set `MapInboundClaims = false` in your web apps' OIDC handler too (`AddOpenIdConnect`), for the same reason.
- Use the `JwtClaimTypes` constants rather than `ClaimTypes.*` everywhere you read claims from IdentityServer tokens.
- After the change, check your authorization policies. Any policy that used `ClaimTypes.Role` or `ClaimTypes.NameIdentifier` must switch to `role` and `sub`.
- Avoid the old workaround of clearing `JwtSecurityTokenHandler.DefaultInboundClaimTypeMap`. Newer ASP.NET Core versions use `JsonWebTokenHandler`, and the per-handler `MapInboundClaims` option is the supported switch.
