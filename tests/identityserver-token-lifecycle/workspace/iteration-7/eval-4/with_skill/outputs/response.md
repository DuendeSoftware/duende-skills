# Custom profile service

```csharp
using System.Security.Claims;
using Duende.IdentityModel;
using Duende.IdentityServer.Extensions;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using Microsoft.Extensions.Logging;

public interface IUserClaimsRepository
{
    Task<IEnumerable<Claim>> GetClaimsAsync(string subjectId);
    Task<bool> IsActiveAsync(string subjectId);
}

public class DatabaseProfileService : DefaultProfileService
{
    private readonly IUserClaimsRepository _repo;

    public DatabaseProfileService(IUserClaimsRepository repo, ILogger<DefaultProfileService> logger)
        : base(logger) => _repo = repo;

    public override async Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        var subjectId = context.Subject.GetSubjectId();
        var claims = await _repo.GetClaimsAsync(subjectId);

        // Only emits claim types requested via identity/API scopes & resources
        context.AddRequestedClaims(claims);

        // Token exchange: pass through the "act" claim (delegation chain)
        if (context.Subject.GetAuthenticationMethod() == OidcConstants.GrantTypes.TokenExchange)
        {
            var act = context.Subject.FindFirst(JwtClaimTypes.Actor);
            if (act != null)
                context.IssuedClaims.Add(act);
        }
    }

    public override async Task IsActiveAsync(IsActiveContext context)
    {
        context.IsActive = await _repo.IsActiveAsync(context.Subject.GetSubjectId());
    }
}

// Hypothetical DB-backed implementation
public class UserClaimsRepository : IUserClaimsRepository
{
    public Task<IEnumerable<Claim>> GetClaimsAsync(string subjectId) =>
        Task.FromResult<IEnumerable<Claim>>(new[]
        {
            new Claim(JwtClaimTypes.Name, "Alice Smith"),
            new Claim(JwtClaimTypes.Email, "alice@example.com"),
            new Claim(JwtClaimTypes.Role, "admin")
        });

    public Task<bool> IsActiveAsync(string subjectId) => Task.FromResult(true);
}
```

## Registration (Program.cs)

```csharp
builder.Services.AddScoped<IUserClaimsRepository, UserClaimsRepository>();

builder.Services.AddIdentityServer()
    .AddInMemoryClients(/* ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryApiResources(/* ... */)
    .AddInMemoryIdentityResources(/* ... */)
    .AddTestUsers(/* ... */)
    .AddProfileService<DatabaseProfileService>(); // after AddTestUsers, which registers its own profile service
```

Notes:
- `AddRequestedClaims` filters by `context.RequestedClaimTypes` (derived from requested scopes like `profile` and API resource `UserClaims`), so e.g. `email` only appears if a scope requesting it was granted. `IssuedClaims.AddRange` would bypass that filter — used only for `act` deliberately.
- `context.Caller` tells you whether it's for an ID token, access token, or userinfo; for userinfo `Subject` comes from the access token.
- `AddProfileService` must be called after `AddTestUsers` so it wins.
