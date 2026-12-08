# Resource-based authorization for documents

A policy attribute runs before the document is loaded, so it can't depend on the document. Instead, load the document first, then call `IAuthorizationService.AuthorizeAsync(user, document, operation)` with a handler that takes the resource.

## Authorization/Operations.cs

```csharp
using Microsoft.AspNetCore.Authorization.Infrastructure;

public static class Operations
{
    public static readonly OperationAuthorizationRequirement Read = new() { Name = nameof(Read) };
    public static readonly OperationAuthorizationRequirement Edit = new() { Name = nameof(Edit) };
}
```

## Models/Document.cs

```csharp
public record Document(int Id, string Title, string Department, string OwnerId);
```

## Authorization/DocumentAuthorizationHandler.cs

```csharp
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Authorization.Infrastructure;

public class DocumentAuthorizationHandler
    : AuthorizationHandler<OperationAuthorizationRequirement, Document>
{
    protected override Task HandleRequirementAsync(
        AuthorizationHandlerContext context,
        OperationAuthorizationRequirement requirement,
        Document resource)
    {
        if (requirement.Name == Operations.Read.Name)
        {
            // Same department can read
            if (context.User.HasClaim("department", resource.Department))
                context.Succeed(requirement);
        }
        else if (requirement.Name == Operations.Edit.Name)
        {
            // Only the owner can edit
            var sub = context.User.FindFirst("sub")?.Value;
            if (sub is not null && sub == resource.OwnerId)
                context.Succeed(requirement);
        }

        // No Fail(): not succeeding means denied unless another handler succeeds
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
        // Keep "sub" as "sub" rather than mapping to ClaimTypes.NameIdentifier
        options.MapInboundClaims = false;
    });

builder.Services.AddAuthorization();
builder.Services.AddSingleton<IAuthorizationHandler, DocumentAuthorizationHandler>();

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

// ... products/admin endpoints unchanged ...

static Document? LoadDocument(int id) =>
    new Document(id, "Quarterly Report", "finance", "user-1"); // replace with repository

app.MapGet("/documents/{id}", async (int id, ClaimsPrincipal user, IAuthorizationService authz) =>
{
    var doc = LoadDocument(id);
    if (doc is null) return Results.NotFound();

    var result = await authz.AuthorizeAsync(user, doc, Operations.Read);
    return result.Succeeded ? Results.Ok(doc) : Results.Forbid();
})
.RequireAuthorization();

app.MapPut("/documents/{id}", async (int id, Document update, ClaimsPrincipal user, IAuthorizationService authz) =>
{
    var doc = LoadDocument(id);
    if (doc is null) return Results.NotFound();

    var result = await authz.AuthorizeAsync(user, doc, Operations.Edit);
    if (!result.Succeeded) return Results.Forbid();

    // apply update...
    return Results.NoContent();
})
.RequireAuthorization();

app.MapGet("/health", () => Results.Ok("healthy"));

app.Run();
```

## Notes
- `.RequireAuthorization()` makes sure the user is signed in, which gives **401** when there's no token. The resource check gives **403** when it fails.
- Always check against the document as **stored**, never against the request body. Otherwise a caller could send a different `OwnerId` and pass the check.
- The default JWT handler maps `sub` to `ClaimTypes.NameIdentifier`. `MapInboundClaims = false` keeps the name `sub`. You could instead look up `ClaimTypes.NameIdentifier` in the handler.
- The handler compares requirements by `Name`, so it also works for equivalent requirement instances that aren't the same object as the static fields.
