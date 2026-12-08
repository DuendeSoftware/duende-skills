# `/internal-token` endpoint with `IIdentityServerTools`

```csharp
using System.Security.Claims;
using Duende.IdentityServer;
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    // ... clients, scopes, resources, identity resources, test users unchanged ...
    ;

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseIdentityServer();   // also adds authentication
app.UseAuthorization();

app.MapGet("/", () => "IdentityServer is running");

app.MapGet("/internal-token", async (IIdentityServerTools tools) =>
{
    var token = await tools.IssueClientJwtAsync(
        clientId: "internal_service",
        lifetime: 600,                       // 10 minutes
        audiences: new[] { "backend.api" });

    return Results.Ok(new { access_token = token, token_type = "Bearer", expires_in = 600 });
})
.RequireAuthorization();

app.Run();
```

Notes:
- `IssueClientJwtAsync` signs with IdentityServer's signing key and sets `iss` to the server's issuer, `client_id = internal_service`, `aud = backend.api`.
- `RequireAuthorization()` uses the default policy (authenticated user via the IdentityServer cookie). For service-to-service callers you'd rather protect it with a specific scheme/policy, e.g. `.RequireAuthorization(p => p.RequireAuthenticatedUser().RequireRole("admin"))` or JWT bearer.
- `backend.api` validates the token with standard JWT bearer authentication against this authority, with `Audience = "backend.api"`.
