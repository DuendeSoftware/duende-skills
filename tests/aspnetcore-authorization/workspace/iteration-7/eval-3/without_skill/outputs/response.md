# Custom ScopeRequirement / ScopeHandler supporting space-delimited scopes

Some token issuers put all scopes into a single `scope` claim like `"catalog.read catalog.write"`; others (e.g. Duende IdentityServer) emit one claim per scope. This handler supports both.

## ScopeRequirement.cs
```csharp
using Microsoft.AspNetCore.Authorization;

public sealed class ScopeRequirement : IAuthorizationRequirement
{
    public ScopeRequirement(string scope) => Scope = scope;
    public string Scope { get; }
}
```

## ScopeHandler.cs
```csharp
using Microsoft.AspNetCore.Authorization;

public sealed class ScopeHandler : AuthorizationHandler<ScopeRequirement>
{
    protected override Task HandleRequirementAsync(
        AuthorizationHandlerContext context, ScopeRequirement requirement)
    {
        var hasScope = context.User
            .FindAll("scope")
            .SelectMany(c => c.Value.Split(' ', StringSplitOptions.RemoveEmptyEntries))
            .Any(s => string.Equals(s, requirement.Scope, StringComparison.Ordinal));

        if (hasScope)
        {
            context.Succeed(requirement);
        }
        // Do not call context.Fail(): leaving it unhandled lets other handlers
        // still succeed and results in a denial if none do.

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
        options.MapInboundClaims = false;
    });

builder.Services.AddSingleton<IAuthorizationHandler, ScopeHandler>();

builder.Services.AddAuthorizationBuilder()
    .AddPolicy("catalog.read", policy => policy
        .RequireAuthenticatedUser()
        .AddRequirements(new ScopeRequirement("catalog.read")));

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/products", () => Results.Ok(new[]
{
    new { Id = 1, Name = "Widget", Price = 9.99 },
    new { Id = 2, Name = "Gadget", Price = 19.99 }
})).RequireAuthorization("catalog.read");

// ... other endpoints unchanged ...
app.MapGet("/health", () => Results.Ok("healthy"));

app.Run();
```

Notes:
- The handler is stateless, so a singleton registration is fine.
- Ordinal comparison: scopes are case-sensitive identifiers.
