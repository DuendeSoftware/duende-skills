# Unit testing a custom IProfileService

## The service under test

```csharp
using System.Security.Claims;
using Duende.IdentityServer.Extensions;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;

public interface IUserRepository
{
    Task<AppUser?> FindBySubjectIdAsync(string subjectId);
}

public record AppUser(string SubjectId, string Name, bool IsActive, IReadOnlyList<string> Roles);

public class RoleProfileService(IUserRepository users) : IProfileService
{
    public async Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        var user = await users.FindBySubjectIdAsync(context.Subject.GetSubjectId());
        if (user is null) return;

        var claims = new List<Claim> { new("name", user.Name) };
        claims.AddRange(user.Roles.Select(r => new Claim("role", r)));

        // Only emit claims that were requested via identity resources / API resources
        context.AddRequestedClaims(claims);
    }

    public async Task IsActiveAsync(IsActiveContext context)
    {
        var user = await users.FindBySubjectIdAsync(context.Subject.GetSubjectId());
        context.IsActive = user?.IsActive ?? false;
    }
}
```

## Tests (xUnit + NSubstitute)

```csharp
using System.Security.Claims;
using Duende.IdentityServer.Models;
using NSubstitute;

public class RoleProfileServiceTests
{
    private readonly IUserRepository _repo = Substitute.For<IUserRepository>();
    private readonly RoleProfileService _sut;

    public RoleProfileServiceTests() => _sut = new RoleProfileService(_repo);

    private static ClaimsPrincipal Subject(string sub) =>
        new(new ClaimsIdentity(new[] { new Claim("sub", sub) }, "test"));

    private static ProfileDataRequestContext ProfileContext(string sub, params string[] requestedClaimTypes) =>
        new(Subject(sub),
            new Client { ClientId = "client" },
            caller: "UserInfoEndpoint",
            requestedClaimTypes: requestedClaimTypes);

    [Fact]
    public async Task GetProfileData_adds_roles_from_repository()
    {
        _repo.FindBySubjectIdAsync("1").Returns(new AppUser("1", "Alice", true, new[] { "admin", "editor" }));
        var context = ProfileContext("1", "role", "name");

        await _sut.GetProfileDataAsync(context);

        var roles = context.IssuedClaims.Where(c => c.Type == "role").Select(c => c.Value);
        Assert.Equal(new[] { "admin", "editor" }, roles);
        Assert.Contains(context.IssuedClaims, c => c.Type == "name" && c.Value == "Alice");
        await _repo.Received(1).FindBySubjectIdAsync("1");
    }

    [Fact]
    public async Task GetProfileData_only_issues_requested_claims()
    {
        _repo.FindBySubjectIdAsync("1").Returns(new AppUser("1", "Alice", true, new[] { "admin" }));
        var context = ProfileContext("1", "name"); // role not requested

        await _sut.GetProfileDataAsync(context);

        Assert.DoesNotContain(context.IssuedClaims, c => c.Type == "role");
        Assert.Single(context.IssuedClaims);
    }

    [Fact]
    public async Task GetProfileData_unknown_user_issues_nothing()
    {
        _repo.FindBySubjectIdAsync("x").Returns((AppUser?)null);
        var context = ProfileContext("x", "role");

        await _sut.GetProfileDataAsync(context);

        Assert.Empty(context.IssuedClaims);
    }

    [Theory]
    [InlineData(true, true)]
    [InlineData(false, false)]
    public async Task IsActive_reflects_user_status(bool userActive, bool expected)
    {
        _repo.FindBySubjectIdAsync("1").Returns(new AppUser("1", "Alice", userActive, Array.Empty<string>()));
        var context = new IsActiveContext(Subject("1"), new Client { ClientId = "client" }, "AuthorizeEndpoint");

        await _sut.IsActiveAsync(context);

        Assert.Equal(expected, context.IsActive);
    }

    [Fact]
    public async Task IsActive_false_when_user_missing()
    {
        _repo.FindBySubjectIdAsync("gone").Returns((AppUser?)null);
        var context = new IsActiveContext(Subject("gone"), new Client { ClientId = "client" }, "AccessTokenValidation");

        await _sut.IsActiveAsync(context);

        Assert.False(context.IsActive);
    }
}
```

## Notes

- `ProfileDataRequestContext` and `IsActiveContext` have public constructors, so no host is needed.
- `IsActiveContext` sets `IsActive = true` by default. Always test the inactive and missing-user cases.
- `AddRequestedClaims` filters claims against `RequestedClaimTypes`. Test both a requested and an unrequested claim type, so you notice if the code starts adding claims straight to `IssuedClaims`, which would leak claims.
- `GetSubjectId()` throws when the principal has no `sub` claim, so test principals must include one.
- Moq works just as well: `new Mock<IUserRepository>().Setup(r => r.FindBySubjectIdAsync("1")).ReturnsAsync(...)`.
