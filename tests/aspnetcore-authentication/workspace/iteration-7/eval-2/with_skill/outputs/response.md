# JWT Bearer authentication for the API

## Program.cs

```csharp
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme) // "Bearer"
    .AddJwtBearer(JwtBearerDefaults.AuthenticationScheme, options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "catalog-api"; // must match the ApiResource name in IdentityServer

        // Keep the original JWT claim names (sub, name, role) instead of XML URIs
        options.MapInboundClaims = false;

        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateAudience = true,
            ValidAudience = "catalog-api",
            ValidateIssuer = true,
            ValidateLifetime = true,
            ValidTypes = new[] { "at+jwt" }, // IdentityServer access tokens have this type

            // User.Identity.Name and IsInRole / [Authorize(Roles=...)] read these claims
            NameClaimType = "name",
            RoleClaimType = "role"
        };
    });

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!");

app.MapGet("/me", (HttpContext ctx) => new
{
    Name = ctx.User.Identity?.Name,
    Sub = ctx.User.FindFirst("sub")?.Value
}).RequireAuthorization();

app.MapGet("/admin", () => "admin only")
    .RequireAuthorization(p => p.RequireRole("admin"));

app.Run();
```

## Why each setting matters
- **`MapInboundClaims = false`:** without it, the handler renames `role` and `name` to long XML URIs. Your role checks and `User.FindFirst("sub")` then quietly stop matching.
- **`NameClaimType` / `RoleClaimType`:** these tell ASP.NET Core which claims feed `User.Identity.Name` and `User.IsInRole`.
- **Audience:** the token's `aud` must contain `catalog-api`. Otherwise the request fails with a 401 ("audience invalid").
- **Middleware order:** `UseAuthentication` must run before `UseAuthorization`.
- **IdentityServer side:** IdentityServer must issue the `name` and `role` claims into the access token. List them in the `UserClaims` of the ApiResource or ApiScope.
