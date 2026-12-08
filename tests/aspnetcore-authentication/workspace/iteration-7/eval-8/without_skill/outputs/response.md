# `User.FindFirst("sub")` returns null

## Cause
Inbound claim type mapping. The Microsoft JWT handlers (used by both the OpenIdConnect and JwtBearer handlers) map short JWT claim names to long WS-* / XML URI claim types by default. `sub` becomes

`http://schemas.xmlsoap.org/ws/2005/05/identity/claims/nameidentifier` (`ClaimTypes.NameIdentifier`)

So the claim is there, just under a different type. `User.FindFirst(ClaimTypes.NameIdentifier)` would find it. Similarly `role` → `ClaimTypes.Role`, `email` → `ClaimTypes.Email`, etc.

## Fix: turn off the mapping

```csharp
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.OpenIdConnect;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(options =>
{
    options.DefaultScheme = CookieAuthenticationDefaults.AuthenticationScheme;
    options.DefaultChallengeScheme = OpenIdConnectDefaults.AuthenticationScheme;
})
.AddCookie()
.AddOpenIdConnect(options =>
{
    var auth = builder.Configuration.GetSection("Authentication");
    options.Authority = auth["Authority"];
    options.ClientId = auth["ClientId"];
    options.ClientSecret = auth["ClientSecret"];
    options.ResponseType = "code";
    options.SaveTokens = true;

    options.MapInboundClaims = false;   // keep "sub", "name", "role" as-is
    options.TokenValidationParameters.NameClaimType = "name";
    options.TokenValidationParameters.RoleClaimType = "role";
});

builder.Services.AddAuthorization();

var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", (System.Security.Claims.ClaimsPrincipal user) =>
    $"sub = {user.FindFirst("sub")?.Value}").RequireAuthorization();

app.Run();
```

For an API using JwtBearer, set `options.MapInboundClaims = false` there too. Alternatively clear the global maps (`JwtSecurityTokenHandler.DefaultInboundClaimTypeMap.Clear()` and `JsonWebTokenHandler.DefaultInboundClaimTypeMap.Clear()`) before configuring auth.

Important: existing auth cookies were issued with the mapped claim types — sign out / clear cookies after changing this. Also, with mapping off, set `NameClaimType`/`RoleClaimType` so `User.Identity.Name` and role checks still work.

Other things to check if still null: the `sub` claim might be removed by a `ClaimActions` config, or you're reading `User` in a request authenticated by a different scheme.
