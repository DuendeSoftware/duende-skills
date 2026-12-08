# Custom IProfileService with `department` and `tenant_id`

You need to do three things:

1. Write a profile service. Derive it from `DefaultProfileService` and load the user's claims from your database.
2. Declare `department` in a resource's `UserClaims` so it is requested. IdentityServer only issues claims that a requested scope asks for, so a claim the profile service emits is dropped unless a scope requests it.
3. Add `tenant_id` straight to `context.IssuedClaims`, so it skips scope filtering and is always present.

## 1. The user repository (your DB abstraction)

```csharp
public sealed record AppUser(string SubjectId, string DisplayName, string Email,
    string Department, string TenantId, bool IsEnabled);

public interface IUserRepository
{
    Task<AppUser?> FindBySubjectIdAsync(string subjectId, CancellationToken ct = default);
}

// e.g. an EF Core implementation
public sealed class EfUserRepository(AppDbContext db) : IUserRepository
{
    public Task<AppUser?> FindBySubjectIdAsync(string subjectId, CancellationToken ct = default) =>
        db.Users.AsNoTracking()
          .Where(u => u.SubjectId == subjectId)
          .Select(u => new AppUser(u.SubjectId, u.DisplayName, u.Email, u.Department, u.TenantId, u.IsEnabled))
          .FirstOrDefaultAsync(ct);
}
```

## 2. The profile service

```csharp
using System.Security.Claims;
using Duende.IdentityModel;
using Duende.IdentityServer.Extensions;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;

public sealed class ApplicationProfileService : DefaultProfileService
{
    private readonly IUserRepository _users;
    private readonly ILogger<ApplicationProfileService> _logger;

    public ApplicationProfileService(IUserRepository users, ILogger<ApplicationProfileService> logger)
        : base(logger)
    {
        _users = users;
        _logger = logger;
    }

    public override async Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        var subjectId = context.Subject.GetSubjectId();
        var user = await _users.FindBySubjectIdAsync(subjectId);
        if (user is null)
        {
            _logger.LogWarning("Profile service: user {SubjectId} not found", subjectId);
            return;
        }

        // Mandatory: tenant_id is ALWAYS issued, regardless of requested scopes.
        // IssuedClaims bypasses RequestedClaimTypes filtering.
        context.IssuedClaims.Add(new Claim("tenant_id", user.TenantId));

        // Scope-filtered claims: only emitted when a requested resource lists them
        // in UserClaims (and the user consented).
        var claims = new List<Claim>
        {
            new(JwtClaimTypes.Name, user.DisplayName),
            new(JwtClaimTypes.Email, user.Email),
            new("department", user.Department),
        };
        context.AddRequestedClaims(claims);

        context.LogIssuedClaims(_logger);
    }

    public override async Task IsActiveAsync(IsActiveContext context)
    {
        var user = await _users.FindBySubjectIdAsync(context.Subject.GetSubjectId());
        context.IsActive = user is { IsEnabled: true };
    }
}
```

Use `AddRequestedClaims` for `department` and not `IssuedClaims.AddRange(...)`. That way it respects scopes and user consent. Only `tenant_id` skips the filter, because you need it in every token.

## 3. Declare `department` on a scope and register the service

```csharp
builder.Services.AddDbContext<AppDbContext>(/* ... */);
builder.Services.AddScoped<IUserRepository, EfUserRepository>();

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
})
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddTestUsers(TestUsers.Users)              // registers TestUserProfileService…
    .AddProfileService<ApplicationProfileService>(); // …so register yours AFTER to override it
```

```csharp
public static IEnumerable<ApiScope> ApiScopes =>
[
    new ApiScope("api1", "My API")
    {
        // Without this, "department" is never in RequestedClaimTypes
        // and AddRequestedClaims filters it out of the access token.
        UserClaims = { "department" }
    }
];
```

If the web client also needs `department` in the id_token or from userinfo, add an identity resource:

```csharp
new IdentityResource("department_info", ["department"], "Your department")
```

Then add `"department_info"` to the interactive client's `AllowedScopes`, and have the client request it.

## Notes

- **Register after `AddTestUsers`.** `AddTestUsers` registers its own profile service. Calling `AddProfileService<T>()` after it replaces that service. In production, drop the test users and load users from your store.
- **`tenant_id` with client credentials.** The `m2m.client` has no user, so the profile service is not called. Tokens for that client contain no user `tenant_id`. If APIs need a tenant there too, add a client claim (`Claims = { new ClientClaim("tenant_id", "...") }`, optionally with `ClientClaimsPrefix = ""`).
- **Data types.** Set `ClaimValueType` (for example `ClaimValueTypes.Integer64`) on any numeric or JSON claims, or they are written to the token as strings.
- **Caching.** `GetProfileDataAsync` runs on every token issuance, including refreshes. Cache expensive lookups (for example `IMemoryCache` keyed by `subjectId`), with a TTL shorter than the access token lifetime.
- **APIs.** Set `MapInboundClaims = false` on the JWT bearer handler so APIs read `tenant_id`, `sub` and the other claims under their short names.
