# Different claims for identity vs access tokens

`ProfileDataRequestContext.Caller` tells you why the profile service is being called. Constants live in `IdentityServerConstants.ProfileDataCallers`:

- `ClaimsProviderIdentityToken` — building the id_token
- `ClaimsProviderAccessToken` — building the access token
- `UserInfoEndpoint` — /connect/userinfo

```csharp
using System.Security.Claims;
using Duende.IdentityServer;
using Duende.IdentityServer.Extensions;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;

public class TokenAwareProfileService(IUserStore users) : IProfileService
{
    public async Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        var user = await users.FindBySubjectAsync(context.Subject.GetSubjectId());
        if (user is null) return;

        switch (context.Caller)
        {
            case IdentityServerConstants.ProfileDataCallers.ClaimsProviderIdentityToken:
                // keep the id_token small
                context.AddRequestedClaims([new Claim("name", user.Name)]);
                break;

            case IdentityServerConstants.ProfileDataCallers.ClaimsProviderAccessToken:
                context.AddRequestedClaims(
                [
                    new Claim("name", user.Name),
                    new Claim("department", user.Department),
                    new Claim("tenant_id", user.TenantId),
                    .. user.Roles.Select(r => new Claim("role", r))
                ]);
                break;

            case IdentityServerConstants.ProfileDataCallers.UserInfoEndpoint:
                context.AddRequestedClaims(
                [
                    new Claim("name", user.Name),
                    new Claim("email", user.Email)
                ]);
                break;
        }
    }

    public async Task IsActiveAsync(IsActiveContext context)
        => context.IsActive = await users.IsActiveAsync(context.Subject.GetSubjectId());
}
```

Declare the access token claims on the API scope so they're requested:
```csharp
new ApiScope("api1", "My API", ["name", "department", "tenant_id", "role"])
```

Register (after `AddTestUsers`, which registers its own profile service):
```csharp
.AddTestUsers(TestUsers.Users)
.AddProfileService<TokenAwareProfileService>();
```

Keep the id_token small by default: leave `Client.AlwaysIncludeUserClaimsInIdToken = false` (the default). Then for the code flow, identity resource claims go to userinfo, not the id_token, and the client fetches them with `GetClaimsFromUserInfoEndpoint = true`.
