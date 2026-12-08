# Getting User Management claims into tokens

Claims flow into tokens through IdentityServer's `IProfileService`. User Management provides (or you write) a profile service that loads the user and emits the claims requested by the client's scopes.

## Program.cs
```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
    options.UserInteraction.LoginUrl = "/Account/Login";
    options.UserInteraction.LogoutUrl = "/Account/Logout";
})
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddUserManagement()
    .AddSqliteStore("Data Source=users.db")
    .AddProfileService<UserManagementProfileService>();

builder.Services.AddRazorPages();
var app = builder.Build();
app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();
app.MapRazorPages();
app.Run();
```

## Identity resource for custom attributes
```csharp
public static IEnumerable<IdentityResource> IdentityResources =>
[
    new IdentityResources.OpenId(),
    new IdentityResources.Profile(),
    new IdentityResources.Email(),
    new IdentityResource("custom_profile", ["department", "employee_id"])
];
```
Add `"custom_profile"` to the client's `AllowedScopes` and request it. For ID tokens directly (rather than userinfo), set `AlwaysIncludeUserClaimsInIdToken = true` on the client.

## Profile service
```csharp
public class UserManagementProfileService(IUserStore users) : IProfileService
{
    public async Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        var user = await users.FindBySubjectIdAsync(context.Subject.GetSubjectId());
        if (user is null) return;
        var claims = new List<Claim>
        {
            new("email", user.Email),
            new("email_verified", user.EmailVerified.ToString().ToLower()),
            new("name", user.DisplayName ?? "")
        };
        claims.AddRange(user.Attributes.Select(a => new Claim(a.Key, a.Value)));
        context.AddRequestedClaims(claims); // filters by requested claim types
    }

    public async Task IsActiveAsync(IsActiveContext context)
    {
        var user = await users.FindBySubjectIdAsync(context.Subject.GetSubjectId());
        context.IsActive = user is { IsEnabled: true };
    }
}
```
