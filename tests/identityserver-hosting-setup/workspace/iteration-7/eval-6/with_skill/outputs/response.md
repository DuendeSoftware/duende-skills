# Custom claims factory + inactive users

`CustomProfileService.cs`:
```csharp
using Duende.IdentityServer.AspNetIdentity;
using Microsoft.AspNetCore.Identity;

public class CustomProfileService : ProfileService<ApplicationUser>
{
    public CustomProfileService(
        UserManager<ApplicationUser> userManager,
        IUserClaimsPrincipalFactory<ApplicationUser> claimsFactory)
        : base(userManager, claimsFactory) { }

    protected override Task<bool> IsUserActiveAsync(ApplicationUser user)
        => Task.FromResult(user.IsEnabled); // your custom property
}
```
(`IsUserActiveAsync` is the hook used by `IsActiveAsync`; the default returns `true` because ASP.NET Identity has no "inactive" concept. You may also include lockout: `user.IsEnabled && !(user.LockoutEnd > DateTimeOffset.UtcNow)`.)

`Program.cs`:
```csharp
using Microsoft.AspNetCore.Identity;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentity<ApplicationUser, IdentityRole>()
    .AddEntityFrameworkStores<ApplicationDbContext>()
    .AddDefaultTokenProviders()
    .AddClaimsPrincipalFactory<CustomClaimsPrincipalFactory>();
// equivalent: builder.Services.AddScoped<IUserClaimsPrincipalFactory<ApplicationUser>, CustomClaimsPrincipalFactory>();

// Must be registered BEFORE AddAspNetIdentity – IdentityServer wraps it
builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    .AddAspNetIdentity<ApplicationUser>()
    .AddProfileService<CustomProfileService>();  // after AddAspNetIdentity so it replaces the default

var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!");
app.Run();
```

How it fits:
- `AddAspNetIdentity` registers a wrapping `IUserClaimsPrincipalFactory` that resolves your `CustomClaimsPrincipalFactory`, calls it, then layers IdentityServer claims (`sub`, etc.) on top.
- `ProfileService<ApplicationUser>` uses that factory to issue claims — filtered by requested claim types (add your custom claim types to an `IdentityResource`/`ApiScope` `UserClaims` so they're emitted).
- When `IsActiveAsync` returns false, IdentityServer refuses tokens (including refresh-token redemption) and treats the session as invalid.
