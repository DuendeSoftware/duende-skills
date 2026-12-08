# `/internal-token` endpoint using `IIdentityServerTools`

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    .AddInMemoryClients(/* ... unchanged ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryApiResources(/* ... */)
    .AddInMemoryIdentityResources(/* ... */)
    .AddTestUsers(/* ... */);

// IdentityServer's cookie scheme is the default; require an authenticated caller
builder.Services.AddAuthorization();

var app = builder.Build();

app.UseIdentityServer();      // includes UseAuthentication
app.UseAuthorization();

app.MapGet("/", () => "IdentityServer is running");

app.MapGet("/internal-token", async (IIdentityServerTools tools) =>
{
    var token = await tools.IssueClientJwtAsync(
        clientId: "internal_service",
        lifetime: 600,                          // 10 minutes
        audiences: new[] { "backend.api" });

    return Results.Ok(new { access_token = token, token_type = "Bearer", expires_in = 600 });
})
.RequireAuthorization();

app.Run();
```

Notes:
- `IIdentityServerTools` signs with IdentityServer's current signing key and sets `iss` from the current request, so `backend.api` validates it against the normal JWKS/discovery.
- `IssueClientJwtAsync` also accepts `scopes` and `additionalClaims` if the backend needs them.
- `RequireAuthorization()` uses the default policy (authenticated user via IdentityServer's cookie). For a stricter gate, define a named policy (e.g. role or specific users) and pass it.
- Don't expose this to arbitrary users in production: anyone authorized can mint `internal_service` tokens. Prefer calling `IIdentityServerTools` directly from server-side extensibility code where possible.
