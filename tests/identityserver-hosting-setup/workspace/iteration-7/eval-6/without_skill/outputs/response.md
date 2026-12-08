# Custom claims factory + IsActive

**Registration (`Program.cs`):**
```csharp
builder.Services.AddIdentity<ApplicationUser, IdentityRole>()
    .AddEntityFrameworkStores<ApplicationDbContext>()
    .AddDefaultTokenProviders()
    .AddClaimsPrincipalFactory<CustomClaimsPrincipalFactory>();

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    .AddAspNetIdentity<ApplicationUser>()
    .AddProfileService<CustomProfileService>();   // after AddAspNetIdentity
```

`AddAspNetIdentity` uses Identity's `IUserClaimsPrincipalFactory<TUser>` inside its `ProfileService<TUser>`, so claims from your factory flow into tokens — but only claim types that are requested via scopes/identity resources (`UserClaims`) are emitted.

**CustomClaimsPrincipalFactory.cs:**
```csharp
public class CustomClaimsPrincipalFactory : UserClaimsPrincipalFactory<ApplicationUser, IdentityRole>
{
    public CustomClaimsPrincipalFactory(UserManager<ApplicationUser> um, RoleManager<IdentityRole> rm,
        IOptions<IdentityOptions> o) : base(um, rm, o) { }

    protected override async Task<ClaimsIdentity> GenerateClaimsAsync(ApplicationUser user)
    {
        var id = await base.GenerateClaimsAsync(user);
        id.AddClaim(new Claim("department", user.Department ?? ""));
        return id;
    }
}
```

**CustomProfileService.cs:**
```csharp
using Duende.IdentityServer.AspNetIdentity;
using Duende.IdentityServer.Models;

public class CustomProfileService : ProfileService<ApplicationUser>
{
    public CustomProfileService(UserManager<ApplicationUser> userManager,
        IUserClaimsPrincipalFactory<ApplicationUser> claimsFactory)
        : base(userManager, claimsFactory) { }

    protected override async Task IsActiveAsync(IsActiveContext context, ApplicationUser user)
    {
        await base.IsActiveAsync(context, user);   // handles lockout etc.
        if (context.IsActive && !user.IsActive)
            context.IsActive = false;
    }
}
```

Setting `IsActive = false` prevents token issuance (including refresh tokens and userinfo) for that user. Make sure the claim types (e.g. `department`) are listed in an `IdentityResource` or `ApiResource`/`ApiScope` `UserClaims` so they're emitted.
