# Scope-based policies for the products API

Scopes describe what the **client** may do. Define one policy per scope in one place, then attach each policy to its endpoint with `RequireAuthorization`.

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
    options.AddPolicy("catalog.read", policy =>
    {
        policy.RequireAuthenticatedUser();
        policy.RequireClaim("scope", "catalog.read");
    });

    options.AddPolicy("catalog.write", policy =>
    {
        policy.RequireAuthenticatedUser();
        policy.RequireClaim("scope", "catalog.write");
    });
});

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/products", () => Results.Ok(new[]
{
    new { Id = 1, Name = "Widget", Price = 9.99 },
    new { Id = 2, Name = "Gadget", Price = 19.99 }
}))
.RequireAuthorization("catalog.read");

app.MapPost("/products", (object product) => Results.Created("/products/3", product))
    .RequireAuthorization("catalog.write");

app.MapDelete("/products/{id}", (int id) => Results.NoContent());

app.MapGet("/admin/users", () => Results.Ok(new[] { "alice", "bob" }));
app.MapPost("/admin/users", (object user) => Results.Created("/admin/users/3", user));

app.MapGet("/documents/{id}", (int id) =>
    Results.Ok(new { Id = id, Title = "Quarterly Report", Department = "finance", OwnerId = "user-1" }));
app.MapPut("/documents/{id}", (int id, object doc) => Results.NoContent());

app.MapGet("/health", () => Results.Ok("healthy"));

app.Run();
```

## Notes
- `app.UseAuthorization()` is required. Without it, the policies on the endpoints are never enforced.
- `RequireClaim("scope", ...)` works when the JWT sends `scope` as a JSON array, which is IdentityServer's default. If IdentityServer has `EmitScopesAsSpaceDelimitedStringInJwt = true`, the scope arrives as one string, such as `"catalog.read catalog.write"`. In that case, use a custom `ScopeRequirement` and handler that split the string.
- A missing token returns **401**. A valid token without the scope returns **403**.
- Think about adding a `FallbackPolicy` so the endpoints that aren't covered here (DELETE, admin, documents) are still protected by default.
