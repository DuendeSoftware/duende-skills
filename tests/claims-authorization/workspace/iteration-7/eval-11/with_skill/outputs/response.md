# Stale role claims on refresh

## Default behavior

`Client.UpdateAccessTokenClaimsOnRefresh` defaults to `false`. When a refresh token is redeemed, IdentityServer:

- calls `IProfileService.IsActiveAsync` (with `Caller = ProfileIsActiveCallers.RefreshTokenValidation`) to check the user is still allowed in;
- does not call `GetProfileDataAsync`. It reuses the claims captured when the refresh token was first issued.

So a user who lost a role keeps getting it in each refreshed access token, until the refresh token expires or they sign in again.

## Fix: re-run the profile service on refresh

```csharp
new Client
{
    ClientId = "interactive",
    ClientName = "Interactive Client",
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    ClientSecrets = { new Secret("secret".Sha256()) },
    RedirectUris = { "https://localhost:5002/signin-oidc" },
    PostLogoutRedirectUris = { "https://localhost:5002/signout-callback-oidc" },
    AllowedScopes = { "openid", "profile", "email", "api1", "offline_access" },
    AllowOfflineAccess = true,

    UpdateAccessTokenClaimsOnRefresh = true,   // GetProfileDataAsync runs on every refresh

    AccessTokenLifetime = 300,                 // short-lived ATs limit staleness window
    RefreshTokenUsage = TokenUsage.OneTimeOnly,
    RefreshTokenExpiration = TokenExpiration.Sliding,
    SlidingRefreshTokenLifetime = 60 * 60 * 8
}
```

Your profile service must load roles from the database, not from `context.Subject`. On refresh, `Subject` is the principal stored with the refresh token, so copying its role claims would bring the stale roles back:

```csharp
public sealed class ApplicationProfileService(
    IUserRepository users, ILogger<ApplicationProfileService> logger)
    : DefaultProfileService(logger)
{
    public override async Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        var sub = context.Subject.GetSubjectId();
        var roles = await users.GetRolesAsync(sub);          // current state from DB

        context.AddRequestedClaims(roles.Select(r => new Claim(JwtClaimTypes.Role, r)));
    }

    public override async Task IsActiveAsync(IsActiveContext context)
    {
        var user = await users.FindBySubjectIdAsync(context.Subject.GetSubjectId());
        context.IsActive = user is { IsEnabled: true };
    }
}
```

```csharp
public static IEnumerable<ApiScope> ApiScopes =>
[
    new ApiScope("api1", "My API") { UserClaims = { JwtClaimTypes.Role } }
];
```

```csharp
builder.Services.AddIdentityServer(o => o.EmitStaticAudienceClaim = true)
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddTestUsers(TestUsers.Users)
    .AddProfileService<ApplicationProfileService>();   // after AddTestUsers
```

## Things to keep in mind

- **Already-issued access tokens stay valid.** JWTs keep their roles until they expire. Keep `AccessTokenLifetime` short. If you need immediate revocation, use reference tokens with introspection.
- **Caching.** If you cache profile claims (for example 5 minutes per `subjectId`), clear that cache when roles change, or a refresh will still return the old roles.
- **Full lockout.** If the user should lose access entirely, have `IsActiveAsync` return `false` and also revoke their persisted grants (`IPersistedGrantService.RemoveAllGrantsAsync(sub)`). Otherwise refreshes just fail with no explanation.
- **Cost.** `GetProfileDataAsync` now runs on every refresh, so make the lookup efficient.
