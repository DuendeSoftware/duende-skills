# `organization` identity resource

## Program.cs

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    options.Events.RaiseErrorEvents = true;
    options.Events.RaiseInformationEvents = true;
    options.Events.RaiseFailureEvents = true;
    options.Events.RaiseSuccessEvents = true;
})
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();

app.UseIdentityServer();
app.UseAuthorization();

app.MapGet("/", () => "IdentityServer is running");

app.Run();

public static class Config
{
    public static IEnumerable<IdentityResource> IdentityResources =>
        new IdentityResource[]
        {
            new IdentityResources.OpenId(),   // mandatory: sub claim
            new IdentityResources.Profile(),  // name, family_name, given_name, ...

            new IdentityResource(
                name: "organization",
                displayName: "Your organization info",
                userClaims: new[] { "org_id", "org_name", "org_role" })
            {
                Description = "Organization ID, name and your role in it",
                Required = true // can't be deselected on the consent screen
            }
        };

    public static IEnumerable<ApiScope> ApiScopes => Array.Empty<ApiScope>();
    public static IEnumerable<Client> Clients => Array.Empty<Client>();
}
```

## Notes

- `Required = true` means the scope is shown on consent but the user can't uncheck it.
- Clients must list `"organization"` in `AllowedScopes` (along with `openid`) and request it via the `scope` parameter.
- The resource only declares claim *types*; supply the values from your `IProfileService` (e.g. `context.AddRequestedClaims(...)` with `org_id`, `org_name`, `org_role`). They're returned from the userinfo endpoint, or in the id_token when `AlwaysIncludeUserClaimsInIdToken = true`.
