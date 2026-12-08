# Custom identity resource `employee_info`

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

var identityResources = new IdentityResource[]
{
    new IdentityResources.OpenId(),
    new IdentityResources.Profile(),
    new IdentityResource(
        name: "employee_info",
        displayName: "Employee information",
        userClaims: new[] { "employee_id", "department", "hire_date" })
    {
        Description = "Your employee ID, department and hire date",
        Emphasize = true
    }
};

var clients = new[]
{
    new Client
    {
        ClientId = "hr-portal",
        ClientName = "HR Portal",
        ClientSecrets = { new Secret(builder.Configuration["Clients:HrPortal:Secret"]!.Sha256()) },
        AllowedGrantTypes = GrantTypes.Code,
        RequirePkce = true,
        RedirectUris = { "https://hr.example.com/signin-oidc" },
        PostLogoutRedirectUris = { "https://hr.example.com/signout-callback-oidc" },
        AllowOfflineAccess = true,
        AllowedScopes = { "openid", "profile", "employee_info" },
        // optionally put claims in the id_token instead of fetching from userinfo:
        // AlwaysIncludeUserClaimsInIdToken = true
    }
};

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(identityResources)
    .AddInMemoryClients(clients)
    .AddProfileService<EmployeeProfileService>();

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

## Profile service (supplies the claim values)
The identity resource only says *which* claim types belong to the scope. Your `IProfileService` supplies the values:

```csharp
using System.Security.Claims;
using Duende.IdentityServer.Extensions;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;

public class EmployeeProfileService : IProfileService
{
    public async Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        var subjectId = context.Subject.GetSubjectId();
        var employee = await LookupEmployee(subjectId); // your store

        var claims = new List<Claim>
        {
            new("employee_id", employee.Id),
            new("department", employee.Department),
            new("hire_date", employee.HireDate.ToString("yyyy-MM-dd"))
        };

        // only issue the claims that were requested via scopes
        context.AddRequestedClaims(claims);
    }

    public Task IsActiveAsync(IsActiveContext context)
    {
        context.IsActive = true;
        return Task.CompletedTask;
    }

    private Task<(string Id, string Department, DateTime HireDate)> LookupEmployee(string sub)
        => Task.FromResult((sub, "Engineering", new DateTime(2020, 1, 1)));
}
```

## Client side (ASP.NET Core OIDC)
```csharp
options.Scope.Add("employee_info");
options.GetClaimsFromUserInfoEndpoint = true;
options.ClaimActions.MapUniqueJsonKey("employee_id", "employee_id");
options.ClaimActions.MapUniqueJsonKey("department", "department");
options.ClaimActions.MapUniqueJsonKey("hire_date", "hire_date");
```
