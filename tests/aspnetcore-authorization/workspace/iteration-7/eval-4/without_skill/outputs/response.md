# Admin endpoints in a MapGroup with a central policy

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
    .AddPolicy("AdminOnly", policy => policy
        .RequireAuthenticatedUser()
        .RequireRole("admin"));

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

// ... products endpoints ...

var admin = app.MapGroup("/admin")
    .RequireAuthorization("AdminOnly");

admin.MapGet("/users", () => Results.Ok(new[] { "alice", "bob" }));
admin.MapPost("/users", (object user) => Results.Created("/admin/users/3", user));

// ... documents and health endpoints ...

app.Run();
```

Notes:
- Policy defined once in `AddAuthorizationBuilder`; every endpoint added to the group inherits it.
- `RoleClaimType = "role"` matters when `MapInboundClaims = false`, so `RequireRole` looks at the `role` claim from the JWT.
- Need `app.UseAuthorization()` after `UseAuthentication()`.
