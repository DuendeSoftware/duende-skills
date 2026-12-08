# DELETE /products/{id}: require scope AND role

```csharp
using Microsoft.AspNetCore.Authentication.JwtBearer;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.Authority = builder.Configuration["Authentication:Authority"];
        options.Audience = builder.Configuration["Authentication:Audience"];
        options.MapInboundClaims = false;
        options.TokenValidationParameters.RoleClaimType = "role";
    });

builder.Services.AddAuthorizationBuilder()
    .AddPolicy("products.delete", policy => policy
        .RequireAuthenticatedUser()
        .RequireClaim("scope", "catalog.write")   // client permission
        .RequireRole("admin"));                   // user permission

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapDelete("/products/{id}", (int id) => Results.NoContent())
   .RequireAuthorization("products.delete");

// ... other endpoints unchanged ...
app.Run();
```

All requirements in one policy must succeed (AND semantics).

## Why check both?

- **Scope = what the client application is allowed to do on behalf of the user.** It's granted to the client (and consented by the user). It limits the blast radius of a token: a read-only reporting app should never be able to delete products, even if an admin is logged into it.
- **Role = what the user is allowed to do.** A scope says nothing about the user; any user of a client with `catalog.write` would otherwise be able to delete.
- Checking only the scope → any user of a trusted client can delete. Checking only the role → any client an admin logs into (including a less trusted or compromised one, or a stolen token issued to another app) can delete.
- Requiring both gives the effective permission = intersection of client and user permissions — defense in depth and least privilege.

Note: if your issuer sends scopes as one space-delimited string, replace `RequireClaim("scope", ...)` with a custom handler that splits the value.
