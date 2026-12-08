# JWT Bearer authentication for the API

```csharp
using Microsoft.AspNetCore.Authentication.JwtBearer;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(JwtBearerDefaults.AuthenticationScheme, options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "catalog-api";

        // Keep original JWT claim names (sub, name, role) - no XML URI remapping
        options.MapInboundClaims = false;

        options.TokenValidationParameters.NameClaimType = "name";
        options.TokenValidationParameters.RoleClaimType = "role";
        options.TokenValidationParameters.ValidTypes = new[] { "at+jwt" }; // IdentityServer access tokens
    });

builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("Admin", p => p.RequireRole("admin"));
});

var app = builder.Build();

app.UseHttpsRedirection();
app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", (System.Security.Claims.ClaimsPrincipal user) => $"Hello {user.Identity?.Name}")
   .RequireAuthorization();

app.MapGet("/admin", () => "admin only").RequireAuthorization("Admin");

app.Run();
```

Why:
- By default the handler maps inbound claims (`role` → `http://schemas.microsoft.com/ws/2008/06/identity/claims/role`, etc.). Disabling `MapInboundClaims` and explicitly setting `NameClaimType = "name"` and `RoleClaimType = "role"` makes `User.Identity.Name`, `User.IsInRole`, `[Authorize(Roles=...)]` and `RequireRole` work with the claim names IdentityServer emits.
- `Audience = "catalog-api"` requires the token's `aud` to contain `catalog-api` (configure an ApiResource with that name in IdentityServer, and make sure `name`/`role` user claims are included in the access token via the API resource/scope's UserClaims).
- `ValidTypes = at+jwt` guards against ID tokens being used as access tokens (optional).
