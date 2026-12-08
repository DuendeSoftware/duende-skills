# Secure-by-default with a FallbackPolicy

`FallbackPolicy` applies to every endpoint that has no authorization metadata. Setting it to `RequireAuthenticatedUser()` makes the whole API fail closed. Then mark only the endpoints that need to be public with `.AllowAnonymous()`. `UseAuthorization()` must also be added after `UseAuthentication()`.

## Program.cs

```csharp
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Authorization;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.Authority = builder.Configuration["Authentication:Authority"];
        options.Audience = builder.Configuration["Authentication:Audience"];
    });

builder.Services.AddAuthorization(options =>
{
    // Applies to endpoints that have no [Authorize]/RequireAuthorization metadata
    options.FallbackPolicy = new AuthorizationPolicyBuilder()
        .RequireAuthenticatedUser()
        .Build();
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

app.MapGet("/admin/users", () => Results.Ok(new[] { "alice", "bob" }));

app.MapPost("/admin/users", (object user) => Results.Created("/admin/users/3", user));

app.MapGet("/documents/{id}", (int id) =>
    Results.Ok(new { Id = id, Title = "Quarterly Report", Department = "finance", OwnerId = "user-1" }));

app.MapPut("/documents/{id}", (int id, object doc) => Results.NoContent());

// Public: opts out of the fallback policy
app.MapGet("/health", () => Results.Ok("healthy"))
    .AllowAnonymous();

app.Run();
```

## Notes
- `DefaultPolicy` is what a bare `[Authorize]`/`RequireAuthorization()` uses. `FallbackPolicy` is used when an endpoint has **no** authorization metadata. That's why the fallback is the secure-by-default switch.
- Anonymous requests to any endpoint except `/health` now get **401**.
- New endpoints are protected automatically. To make one public, you have to add `.AllowAnonymous()` on purpose.
- The fallback only checks that the user is signed in. Add named policies, such as scope or role policies, for finer-grained checks.
