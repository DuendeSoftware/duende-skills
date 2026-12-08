# Admin endpoints under a MapGroup with a central "admin" policy

Define the role check once, as a named policy in `AddAuthorization`. Then apply it to a route group, so every endpoint in the group inherits it. This avoids repeating role strings on each endpoint.

## Program.cs

```csharp
using Microsoft.AspNetCore.Authentication.JwtBearer;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.Authority = builder.Configuration["Authentication:Authority"];
        options.Audience = builder.Configuration["Authentication:Audience"];
    });

builder.Services.AddAuthorization(options =>
{
    // Central policy definition
    options.AddPolicy("admin", policy =>
    {
        policy.RequireAuthenticatedUser();
        policy.RequireRole("admin");
    });
});

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/products", () => Results.Ok(new[]
{
    new { Id = 1, Name = "Widget", Price = 9.99 },
    new { Id = 2, Name = "Gadget", Price = 19.99 }
}));
app.MapPost("/products", (object product) => Results.Created("/products/3", product));
app.MapDelete("/products/{id}", (int id) => Results.NoContent());

// Admin group: all endpoints inherit the "admin" policy
var admin = app.MapGroup("/admin")
    .RequireAuthorization("admin");

admin.MapGet("/users", () => Results.Ok(new[] { "alice", "bob" }));
admin.MapPost("/users", (object user) => Results.Created("/admin/users/3", user));

app.MapGet("/documents/{id}", (int id) =>
    Results.Ok(new { Id = id, Title = "Quarterly Report", Department = "finance", OwnerId = "user-1" }));
app.MapPut("/documents/{id}", (int id, object doc) => Results.NoContent());

app.MapGet("/health", () => Results.Ok("healthy"));

app.Run();
```

## Notes
- `RequireRole` checks the identity's role claim type. With JWT bearer, a `role` claim is usually mapped to `ClaimTypes.Role`. If your token uses `role` and you've turned off claim mapping (`MapInboundClaims = false`), set `options.TokenValidationParameters.RoleClaimType = "role"` so the role is recognised.
- Any new endpoint added to `admin` is protected automatically.
- Requests without a token get **401**. Signed-in users who aren't admins get **403**.
- For defence in depth, also require an API scope in the policy, for example `policy.RequireClaim("scope", "admin.manage")`. The role restricts the user and the scope restricts the client.
