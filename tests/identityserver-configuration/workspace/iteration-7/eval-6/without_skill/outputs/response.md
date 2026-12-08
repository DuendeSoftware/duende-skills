# `organization` identity resource

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

var identityResources = new IdentityResource[]
{
    new IdentityResources.OpenId(),
    new IdentityResources.Profile(),
    new IdentityResource(
        name: "organization",
        displayName: "Organization",
        userClaims: new[] { "org_id", "org_name", "org_role" })
    {
        Description = "Your organization and your role in it",
        Required = true,   // can't be deselected on the consent screen
        Emphasize = true
    }
};

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(identityResources)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

Notes:
- `Required = true` shows the scope as mandatory (pre-checked and disabled) in the consent UI. `openid` is already required by default.
- Add `"organization"` to a client's `AllowedScopes` so the client can request it.
- Your `IProfileService` must supply the `org_id`, `org_name` and `org_role` values, for example with `context.AddRequestedClaims(claims)`. The resource only says which claim types belong to the scope.
