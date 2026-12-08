# DELETE /products/{id}: require client scope AND user role

Every requirement in a policy must be satisfied (AND logic). Define one named policy that has both the scope requirement and the role requirement.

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
    options.AddPolicy("catalog.delete", policy =>
    {
        policy.RequireAuthenticatedUser();
        policy.RequireClaim("scope", "catalog.write"); // client permission
        policy.RequireRole("admin");                   // user permission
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

app.MapDelete("/products/{id}", (int id) => Results.NoContent())
    .RequireAuthorization("catalog.delete");

app.MapGet("/admin/users", () => Results.Ok(new[] { "alice", "bob" }));
app.MapPost("/admin/users", (object user) => Results.Created("/admin/users/3", user));

app.MapGet("/documents/{id}", (int id) =>
    Results.Ok(new { Id = id, Title = "Quarterly Report", Department = "finance", OwnerId = "user-1" }));
app.MapPut("/documents/{id}", (int id, object doc) => Results.NoContent());

app.MapGet("/health", () => Results.Ok("healthy"));

app.Run();
```

## Why check both?

An access token carries two separate kinds of authority:

- **Scope (`catalog.write`)** is what the **client application** was allowed to do on the user's behalf. Scopes are about delegation, not about what the user is allowed to do.
- **Role (`admin`)** is what the **user** is allowed to do.

If you check only one of them:
- **Only the scope:** any user who signs in through a client allowed `catalog.write` can delete products, including users who aren't admins. A client can request broad scopes, but that doesn't give the user any privileges.
- **Only the role:** an admin using a low-privilege or third-party client, such as a read-only dashboard, could delete products through it. A stolen read-only token belonging to an admin could also be used to delete. The client's limits should restrict what even a powerful user can do through that client.

Requiring both means access is the overlap of the two: an authorised user **and** a client permitted to act. This is least privilege and defence in depth.

## Notes
- If the scope comes as a space-delimited string (IdentityServer's `EmitScopesAsSpaceDelimitedStringInJwt`), replace `RequireClaim` with a custom `ScopeRequirement` and handler that split the string.
- Make sure the role claim type matches your token, for example with `TokenValidationParameters.RoleClaimType = "role"` when inbound claim mapping is turned off.
- An inline alternative is `.RequireAuthorization(p => p.RequireClaim("scope","catalog.write").RequireRole("admin"))`. A named policy is better because it's defined in one place and can be reused.
