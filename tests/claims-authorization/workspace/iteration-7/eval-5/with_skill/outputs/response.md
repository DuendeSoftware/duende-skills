# Different claims per token type with `context.Caller`

`ProfileDataRequestContext.Caller` tells you why the profile service was called:

| `IdentityServerConstants.ProfileDataCallers` | Meaning |
|---|---|
| `ClaimsProviderIdentityToken` | Building the id_token |
| `ClaimsProviderAccessToken` | Building the access token |
| `UserInfoEndpoint` | `/connect/userinfo` call (`Subject` comes from the access token) |

For one authorization-code login with userinfo, the service can be called up to three times, once per caller.

## Profile service

```csharp
using System.Security.Claims;
using Duende.IdentityModel;
using Duende.IdentityServer;
using Duende.IdentityServer.Extensions;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;

public sealed class TokenAwareProfileService : DefaultProfileService
{
    private readonly IUserRepository _users;

    public TokenAwareProfileService(IUserRepository users, ILogger<TokenAwareProfileService> logger)
        : base(logger) => _users = users;

    public override async Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        var user = await _users.FindBySubjectIdAsync(context.Subject.GetSubjectId());
        if (user is null) return;

        switch (context.Caller)
        {
            case IdentityServerConstants.ProfileDataCallers.ClaimsProviderIdentityToken:
                // Identity token goes to the client/browser — keep it small
                context.AddRequestedClaims([ new Claim(JwtClaimTypes.Name, user.DisplayName) ]);
                break;

            case IdentityServerConstants.ProfileDataCallers.ClaimsProviderAccessToken:
                // Access token for APIs — richer application claims
                context.AddRequestedClaims(
                [
                    new Claim(JwtClaimTypes.Name, user.DisplayName),
                    new Claim(JwtClaimTypes.Email, user.Email),
                    new Claim("department", user.Department),
                    new Claim("tenant_id", user.TenantId),
                    new Claim("account_id", user.AccountId.ToString(), ClaimValueTypes.Integer64),
                    new Claim("permissions",
                        System.Text.Json.JsonSerializer.Serialize(user.Permissions),
                        IdentityServerConstants.ClaimValueTypes.Json),
                    .. user.Roles.Select(r => new Claim(JwtClaimTypes.Role, r))
                ]);
                break;

            case IdentityServerConstants.ProfileDataCallers.UserInfoEndpoint:
                // Full profile on demand
                context.AddRequestedClaims(
                [
                    new Claim(JwtClaimTypes.Name, user.DisplayName),
                    new Claim(JwtClaimTypes.Email, user.Email),
                ]);
                break;
        }
    }

    public override async Task IsActiveAsync(IsActiveContext context)
    {
        var user = await _users.FindBySubjectIdAsync(context.Subject.GetSubjectId());
        context.IsActive = user is { IsEnabled: true };
    }
}
```

`AddRequestedClaims` still filters by `RequestedClaimTypes`. To make the identity token always carry `name`, even when `profile` wasn't requested, use `context.IssuedClaims.Add(...)` in that branch.

## Declare the application claims on the API scope

Access-token claims must be requested through a resource's `UserClaims`:

```csharp
public static IEnumerable<ApiScope> ApiScopes =>
[
    new ApiScope("api1", "My API")
    {
        UserClaims = { "name", "email", "department", "tenant_id", "account_id", "permissions", "role" }
    }
];
```

`name` already comes from the `profile` identity resource.

## Register

```csharp
builder.Services.AddIdentityServer(options => options.EmitStaticAudienceClaim = true)
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddTestUsers(TestUsers.Users)
    .AddProfileService<TokenAwareProfileService>();   // after AddTestUsers so it wins
```

## Notes

- The id_token is minimal by default. Don't set `AlwaysIncludeUserClaimsInIdToken = true` on the client, since that pushes all identity claims into it. Have the web app use `GetClaimsFromUserInfoEndpoint = true` instead.
- Set `ClaimValueType` for numeric and JSON claims so they serialize as the right JSON types.
- APIs should set `MapInboundClaims = false`.
