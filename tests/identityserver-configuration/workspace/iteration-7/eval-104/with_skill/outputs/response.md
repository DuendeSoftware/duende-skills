# Custom identity resource `employee_info`

## Program.cs

```csharp
using Duende.IdentityServer;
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
    .AddInMemoryClients(Config.Clients(builder.Configuration))
    .AddProfileService<EmployeeProfileService>(); // supplies the claim values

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
            new IdentityResources.OpenId(),   // mandatory for OIDC
            new IdentityResources.Profile(),
            new IdentityResource(
                name: "employee_info",
                displayName: "Your employee information",
                userClaims: new[] { "employee_id", "department", "hire_date" })
            {
                Description = "Employee ID, department and hire date",
                Emphasize = true
            }
        };

    public static IEnumerable<ApiScope> ApiScopes =>
        new[] { new ApiScope("api1", "Main API") };

    public static IEnumerable<Client> Clients(IConfiguration config) => new[]
    {
        new Client
        {
            ClientId = "hr-portal",
            ClientName = "HR Portal",

            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            ClientSecrets = { new Secret(config["Clients:HrPortal:SecretHash"]) },

            RedirectUris = { "https://hr.example.com/signin-oidc" },
            PostLogoutRedirectUris = { "https://hr.example.com/signout-callback-oidc" },
            FrontChannelLogoutUri = "https://hr.example.com/signout-oidc",

            AllowOfflineAccess = true,

            AllowedScopes =
            {
                IdentityServerConstants.StandardScopes.OpenId,
                IdentityServerConstants.StandardScopes.Profile,
                "employee_info",
                "api1"
            }
        }
    };
}
```

## Profile service (where the claim values come from)

The identity resource only declares *which* claim types belong to the scope; your `IProfileService` provides the values. `context.RequestedClaimTypes` already contains the claims for the requested identity scopes.

```csharp
using System.Security.Claims;
using Duende.IdentityServer.Extensions;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;

public class EmployeeProfileService : IProfileService
{
    private readonly IEmployeeDirectory _directory;
    public EmployeeProfileService(IEmployeeDirectory directory) => _directory = directory;

    public async Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        var employee = await _directory.FindBySubjectAsync(context.Subject.GetSubjectId());
        if (employee is null) return;

        var claims = new List<Claim>
        {
            new("employee_id", employee.Id),
            new("department", employee.Department),
            new("hire_date", employee.HireDate.ToString("yyyy-MM-dd"))
        };
        context.AddRequestedClaims(claims); // filters to requested claim types
    }

    public Task IsActiveAsync(IsActiveContext context)
    {
        context.IsActive = true;
        return Task.CompletedTask;
    }
}
```

## Client side

```csharp
options.Scope.Add("employee_info");
options.GetClaimsFromUserInfoEndpoint = true;
options.ClaimActions.MapUniqueJsonKey("employee_id", "employee_id");
options.ClaimActions.MapUniqueJsonKey("department", "department");
options.ClaimActions.MapUniqueJsonKey("hire_date", "hire_date");
```

By default identity claims are delivered via the userinfo endpoint (set `AlwaysIncludeUserClaimsInIdToken = true` on the client to put them in the id_token). Set `Required = true` on the resource if it should not be optional on the consent screen.
