# Custom profile service

```csharp
using System.Security.Claims;
using Duende.IdentityModel;
using Duende.IdentityServer.Extensions;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;

public interface IUserRepository
{
    Task<UserRecord?> FindBySubjectIdAsync(string subjectId);
}

public record UserRecord(string SubjectId, bool IsActive, IReadOnlyList<Claim> Claims);

public class DatabaseProfileService : IProfileService
{
    private readonly IUserRepository _users;
    private readonly ILogger<DatabaseProfileService> _logger;

    public DatabaseProfileService(IUserRepository users, ILogger<DatabaseProfileService> logger)
    {
        _users = users;
        _logger = logger;
    }

    public async Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        var sub = context.Subject.GetSubjectId();
        var user = await _users.FindBySubjectIdAsync(sub);

        if (user != null)
        {
            // Only emits claims whose type is in context.RequestedClaimTypes
            // (derived from the identity resources / API scopes/resources requested)
            context.AddRequestedClaims(user.Claims);
        }

        // Token exchange: pass through the act claim from the subject
        var act = context.Subject.FindFirst(JwtClaimTypes.Actor);
        if (act != null && !context.IssuedClaims.Any(c => c.Type == JwtClaimTypes.Actor))
        {
            context.IssuedClaims.Add(act);
        }

        context.LogIssuedClaims(_logger);
    }

    public async Task IsActiveAsync(IsActiveContext context)
    {
        var sub = context.Subject.GetSubjectId();
        var user = await _users.FindBySubjectIdAsync(sub);
        context.IsActive = user?.IsActive ?? false;
    }
}
```

## Registration (Program.cs)

```csharp
builder.Services.AddScoped<IUserRepository, EfUserRepository>(); // your DB implementation

builder.Services.AddIdentityServer()
    .AddInMemoryClients(/* ... unchanged ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryApiResources(/* ... */)
    .AddInMemoryIdentityResources(/* ... */)
    .AddProfileService<DatabaseProfileService>();
```

Notes:
- `AddRequestedClaims` filters by `RequestedClaimTypes`, so claims only appear if a requested scope's `UserClaims` includes that type (e.g. add `UserClaims = { "department" }` to `api1`).
- `act` is added unconditionally when present since it's not a user claim requested via scopes; it's set by the token exchange grant validator. `context.Caller` can be checked if you want to restrict it to access tokens.
- Note: `AddTestUsers` also registers a profile service; register `AddProfileService` after it (or drop test users) so yours wins.
