# Resource-based authorization for documents

## Document.cs
```csharp
public sealed record Document(int Id, string Title, string Department, string OwnerId);
```

## DocumentOperations.cs
```csharp
using Microsoft.AspNetCore.Authorization.Infrastructure;

public static class Operations
{
    public static readonly OperationAuthorizationRequirement Read = new() { Name = nameof(Read) };
    public static readonly OperationAuthorizationRequirement Edit = new() { Name = nameof(Edit) };
}
```

## DocumentAuthorizationHandler.cs
```csharp
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Authorization.Infrastructure;

public sealed class DocumentAuthorizationHandler
    : AuthorizationHandler<OperationAuthorizationRequirement, Document>
{
    protected override Task HandleRequirementAsync(
        AuthorizationHandlerContext context,
        OperationAuthorizationRequirement requirement,
        Document resource)
    {
        var user = context.User;

        if (requirement.Name == Operations.Read.Name)
        {
            var department = user.FindFirst("department")?.Value;
            if (department is not null &&
                string.Equals(department, resource.Department, StringComparison.OrdinalIgnoreCase))
            {
                context.Succeed(requirement);
            }
        }
        else if (requirement.Name == Operations.Edit.Name)
        {
            var sub = user.FindFirst("sub")?.Value;
            if (sub is not null && string.Equals(sub, resource.OwnerId, StringComparison.Ordinal))
            {
                context.Succeed(requirement);
            }
        }

        return Task.CompletedTask;
    }
}
```

## Program.cs
```csharp
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Authorization;
using System.Security.Claims;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.Authority = builder.Configuration["Authentication:Authority"];
        options.Audience = builder.Configuration["Authentication:Audience"];
        options.MapInboundClaims = false; // keep "sub" as "sub"
    });

builder.Services.AddAuthorization();
builder.Services.AddSingleton<IAuthorizationHandler, DocumentAuthorizationHandler>();

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

static Document LoadDocument(int id) => new(id, "Quarterly Report", "finance", "user-1");

app.MapGet("/documents/{id}", async (int id, ClaimsPrincipal user, IAuthorizationService authz) =>
{
    var doc = LoadDocument(id);
    var result = await authz.AuthorizeAsync(user, doc, Operations.Read);
    return result.Succeeded ? Results.Ok(doc) : Results.Forbid();
}).RequireAuthorization();

app.MapPut("/documents/{id}", async (int id, Document update, ClaimsPrincipal user, IAuthorizationService authz) =>
{
    var doc = LoadDocument(id);
    var result = await authz.AuthorizeAsync(user, doc, Operations.Edit);
    if (!result.Succeeded) return Results.Forbid();
    // persist update...
    return Results.NoContent();
}).RequireAuthorization();

// ... other endpoints ...
app.Run();
```

Notes:
- Resource-based checks happen inside the handler after loading the resource, because attributes/policies run before the resource is known.
- `RequireAuthorization()` ensures an unauthenticated caller gets 401; a failed resource check returns 403 via `Results.Forbid()`. (Return 404 instead if you don't want to reveal existence.)
- The handler never calls `context.Fail()`, so other handlers could still grant access.
