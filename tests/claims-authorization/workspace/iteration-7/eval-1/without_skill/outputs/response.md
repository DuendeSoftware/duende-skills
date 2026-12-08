# Custom IProfileService with department and tenant_id

## 1. Claims store abstraction
```csharp
public interface IUserClaimsRepository
{
    Task<UserClaimsData?> GetAsync(string subjectId, CancellationToken ct = default);
    Task<bool> IsActiveAsync(string subjectId, CancellationToken ct = default);
}
public record UserClaimsData(string TenantId, string? Department);
```

## 2. Profile service
```csharp
using System.Security.Claims;
using Duende.IdentityServer.Extensions;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;

public class CustomProfileService(IUserClaimsRepository repo, ILogger<CustomProfileService> logger) : IProfileService
{
    public async Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        var sub = context.Subject.GetSubjectId();
        var user = await repo.GetAsync(sub);
        if (user is null) return;

        var claims = new List<Claim> { new("department", user.Department ?? "") };
        if (user.Department is null) claims.Clear();

        // Only adds claims whose types were requested (via UserClaims on scopes/resources)
        context.AddRequestedClaims(claims);

        // tenant_id is ALWAYS emitted, regardless of requested scopes
        if (!context.IssuedClaims.Any(c => c.Type == "tenant_id"))
            context.IssuedClaims.Add(new Claim("tenant_id", user.TenantId));

        context.LogIssuedClaims(logger);
    }

    public async Task IsActiveAsync(IsActiveContext context)
    {
        context.IsActive = await repo.IsActiveAsync(context.Subject.GetSubjectId());
    }
}
```
Note: `AddRequestedClaims` filters by `context.RequestedClaimTypes`; adding directly to `IssuedClaims` bypasses that filter, which is what we want for `tenant_id`. For client-credentials tokens there is no user, so the profile service is not called — use `Client.Claims` if M2M tokens need a tenant too.

## 3. Make `department` requestable
```csharp
public static IEnumerable<IdentityResource> IdentityResources =>
[
    new IdentityResources.OpenId(),
    new IdentityResources.Profile(),
    new IdentityResources.Email(),
    new IdentityResource("org", "Organization", ["department", "tenant_id"])
];

public static IEnumerable<ApiScope> ApiScopes =>
[
    new ApiScope("api1", "My API", ["department", "tenant_id"])
];
```
Add `"org"` to the interactive client's `AllowedScopes` if you want department in the id_token/userinfo too.

## 4. Register
```csharp
builder.Services.AddScoped<IUserClaimsRepository, SqlUserClaimsRepository>();

builder.Services.AddIdentityServer(o => o.EmitStaticAudienceClaim = true)
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddTestUsers(TestUsers.Users)
    .AddProfileService<CustomProfileService>(); // after AddTestUsers so it wins
```
`AddTestUsers` registers its own `TestUserProfileService`; calling `AddProfileService<T>()` afterwards replaces it. If you still need test-user claims, inject/extend `TestUserProfileService` or wrap `DefaultProfileService`.
