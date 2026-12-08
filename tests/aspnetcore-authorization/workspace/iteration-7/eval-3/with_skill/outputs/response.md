# Custom ScopeRequirement and ScopeHandler for space-delimited scopes

When IdentityServer has `EmitScopesAsSpaceDelimitedStringInJwt = true`, the token holds one string, such as `scope: "openid catalog.read catalog.write"`. `RequireClaim("scope", "catalog.read")` then fails, because it compares against the whole string. The handler below handles both shapes: one claim per scope (from a JSON array) and a single space-delimited claim.

## Authorization/ScopeRequirement.cs

```csharp
using Microsoft.AspNetCore.Authorization;

public class ScopeRequirement : IAuthorizationRequirement
{
    public string Scope { get; }

    public ScopeRequirement(string scope) =>
        Scope = scope ?? throw new ArgumentNullException(nameof(scope));
}
```

## Authorization/ScopeHandler.cs

```csharp
using Microsoft.AspNetCore.Authorization;

public class ScopeHandler : AuthorizationHandler<ScopeRequirement>
{
    protected override Task HandleRequirementAsync(
        AuthorizationHandlerContext context,
        ScopeRequirement requirement)
    {
        // Handles both array (multiple "scope" claims) and space-delimited string
        var scopes = context.User.FindAll("scope")
            .SelectMany(c => c.Value.Split(' ', StringSplitOptions.RemoveEmptyEntries));

        if (scopes.Contains(requirement.Scope, StringComparer.Ordinal))
        {
            context.Succeed(requirement);
        }

        // Do NOT call context.Fail(): not succeeding = "no opinion", which denies
        // unless another handler satisfies the requirement.
        return Task.CompletedTask;
    }
}
```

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

// Register the handler; without this the policy silently always denies
builder.Services.AddSingleton<IAuthorizationHandler, ScopeHandler>();

builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("catalog.read", policy =>
    {
        policy.RequireAuthenticatedUser();
        policy.Requirements.Add(new ScopeRequirement("catalog.read"));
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

app.MapPost("/products", (object product) => Results.Created("/products/3", product));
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
- The handler is stateless, so registering it as a singleton is fine. It's registered as `IAuthorizationHandler` so the authorization service picks it up.
- The handler never calls `context.Fail()`. It only calls `Succeed`, so other handlers can still satisfy the requirement.
- `UseAuthorization()` was added after `UseAuthentication()`.
- To add more scope policies, reuse the same requirement, for example `new ScopeRequirement("catalog.write")`.
