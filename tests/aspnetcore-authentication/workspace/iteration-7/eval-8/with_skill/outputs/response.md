# Why `User.FindFirst("sub")` returns null

By default, the Microsoft OIDC and JWT Bearer handlers have `MapInboundClaims = true`. They rename incoming JWT claims to the old WS-* XML claim types:

| JWT claim | What it becomes by default |
|---|---|
| `sub` | `http://schemas.xmlsoap.org/ws/2005/05/identity/claims/nameidentifier` |
| `name` | `http://schemas.xmlsoap.org/ws/2005/05/identity/claims/name` |
| `role` | `http://schemas.microsoft.com/ws/2008/06/identity/claims/role` |
| `email` | `http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress` |

The subject *is* there, but under `ClaimTypes.NameIdentifier`, so `FindFirst("sub")` finds nothing.

## Fix: turn off the mapping

```csharp
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.OpenIdConnect;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(options =>
{
    options.DefaultScheme = CookieAuthenticationDefaults.AuthenticationScheme;
    options.DefaultChallengeScheme = OpenIdConnectDefaults.AuthenticationScheme;
})
.AddCookie()
.AddOpenIdConnect(OpenIdConnectDefaults.AuthenticationScheme, options =>
{
    options.Authority = builder.Configuration["Authentication:Authority"];
    options.ClientId = builder.Configuration["Authentication:ClientId"];
    options.ClientSecret = builder.Configuration["Authentication:ClientSecret"];
    options.ResponseType = "code";
    options.Scope.Clear();
    options.Scope.Add("openid");
    options.Scope.Add("profile");
    options.SaveTokens = true;

    options.MapInboundClaims = false;  // keep "sub", "name", "role", ...

    // Tell ASP.NET Core which claims feed User.Identity.Name and IsInRole
    options.TokenValidationParameters = new TokenValidationParameters
    {
        NameClaimType = "name",
        RoleClaimType = "role"
    };
});

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", (HttpContext ctx) => ctx.User.FindFirst("sub")?.Value)
   .RequireAuthorization();

app.Run();
```

If an API uses `AddJwtBearer`, set `options.MapInboundClaims = false` there as well.

## After the change
1. **Sign in again:** existing cookies still hold the old mapped claims. Sign out, or delete the cookie, and sign in again.
2. **Check the claims:** dump them to confirm the names:
   ```csharp
   app.MapGet("/claims", (HttpContext ctx) =>
       ctx.User.Claims.Select(c => new { c.Type, c.Value })).RequireAuthorization();
   ```
3. **If you can't change the configuration:** `User.FindFirst(ClaimTypes.NameIdentifier)` works with the default mapping. Turning the mapping off is still the cleaner, more predictable fix.

Also check that `UseAuthentication()` runs before `UseAuthorization()`. Otherwise `User` is never populated.
