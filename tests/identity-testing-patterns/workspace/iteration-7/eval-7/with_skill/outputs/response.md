# Unit testing a custom `IProfileService`

Test the profile service on its own. Mock only the external I/O (the user repository), and pass **real** `ProfileDataRequestContext` and `IsActiveContext` instances. Don't mock the context objects.

## The service being tested

This is a typical shape. If yours differs, adjust the tests to match.

```csharp
using Duende.IdentityModel;
using Duende.IdentityServer.Extensions;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using System.Security.Claims;

public interface IUserRepository
{
    Task<IReadOnlyList<string>> GetRolesAsync(string subjectId, CancellationToken ct = default);
    Task<bool> IsActiveAsync(string subjectId, CancellationToken ct = default);
}

public sealed class CustomProfileService(IUserRepository users) : IProfileService
{
    public async Task GetProfileDataAsync(ProfileDataRequestContext context)
    {
        var sub = context.Subject.GetSubjectId();
        var roles = await users.GetRolesAsync(sub);

        var claims = roles.Select(r => new Claim(JwtClaimTypes.Role, r));
        // Only issue the claims that were actually requested for this token or endpoint
        context.AddRequestedClaims(claims);
    }

    public async Task IsActiveAsync(IsActiveContext context)
    {
        context.IsActive = await users.IsActiveAsync(context.Subject.GetSubjectId());
    }
}
```

## Tests (xUnit + Moq)

```csharp
using System.Security.Claims;
using Duende.IdentityModel;
using Duende.IdentityServer.Models;
using Moq;

public class CustomProfileServiceTests
{
    private readonly Mock<IUserRepository> _userRepo = new();
    private readonly CustomProfileService _sut;

    public CustomProfileServiceTests() => _sut = new CustomProfileService(_userRepo.Object);

    private static ClaimsPrincipal Subject(string sub) =>
        new(new ClaimsIdentity([new Claim(JwtClaimTypes.Subject, sub)], "test"));

    [Fact]
    public async Task GetProfileData_AddsRoleClaims_WhenRoleRequested()
    {
        _userRepo.Setup(r => r.GetRolesAsync("user-123", It.IsAny<CancellationToken>()))
                 .ReturnsAsync(["admin", "billing"]);

        var context = new ProfileDataRequestContext(
            subject: Subject("user-123"),
            client: new Client { ClientId = "test.client" },
            caller: "ClaimsProviderAccessToken",
            requestedClaimTypes: [JwtClaimTypes.Role]);

        await _sut.GetProfileDataAsync(context);

        var roles = context.IssuedClaims
            .Where(c => c.Type == JwtClaimTypes.Role)
            .Select(c => c.Value)
            .ToList();

        Assert.Equal(["admin", "billing"], roles);
        _userRepo.Verify(r => r.GetRolesAsync("user-123", It.IsAny<CancellationToken>()), Times.Once);
    }

    [Fact]
    public async Task GetProfileData_DoesNotIssueRoles_WhenNotRequested()
    {
        _userRepo.Setup(r => r.GetRolesAsync("user-123", It.IsAny<CancellationToken>()))
                 .ReturnsAsync(["admin"]);

        var context = new ProfileDataRequestContext(
            subject: Subject("user-123"),
            client: new Client { ClientId = "test.client" },
            caller: "ClaimsProviderIdentityToken",
            requestedClaimTypes: [JwtClaimTypes.Email]); // role not requested

        await _sut.GetProfileDataAsync(context);

        Assert.DoesNotContain(context.IssuedClaims, c => c.Type == JwtClaimTypes.Role);
    }

    [Fact]
    public async Task GetProfileData_UserWithNoRoles_IssuesNothing()
    {
        _userRepo.Setup(r => r.GetRolesAsync("user-123", It.IsAny<CancellationToken>()))
                 .ReturnsAsync([]);

        var context = new ProfileDataRequestContext(
            Subject("user-123"), new Client { ClientId = "test.client" },
            "ClaimsProviderAccessToken", [JwtClaimTypes.Role]);

        await _sut.GetProfileDataAsync(context);

        Assert.Empty(context.IssuedClaims);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task IsActive_ReflectsRepository(bool active)
    {
        _userRepo.Setup(r => r.IsActiveAsync("user-123", It.IsAny<CancellationToken>()))
                 .ReturnsAsync(active);

        var context = new IsActiveContext(
            subject: Subject("user-123"),
            client: new Client { ClientId = "test.client" },
            caller: "AuthorizeEndpoint");

        await _sut.IsActiveAsync(context);

        Assert.Equal(active, context.IsActive);
    }
}
```

## Notes

- **Requested claims:** `AddRequestedClaims` filters claims by `RequestedClaimTypes`. That's why the second test passes `email` and expects no roles. If your service adds claims straight to `context.IssuedClaims`, change that test to match.
- **Inactive users:** `IsActiveContext.IsActive` defaults to `true`. Always cover the `false` path, because that is what blocks token issuance and refresh for deactivated users.
- **Constructors:** in some IdentityServer versions the `ProfileDataRequestContext` and `IsActiveContext` constructors aren't public. If they're inaccessible, test through an in-process IdentityServer (`WebApplicationFactory`) instead. Register the service with `.AddProfileService<CustomProfileService>()` and a mocked repository in `ConfigureTestServices`, issue a real token, and check its `role` claims with `JsonWebTokenHandler.ReadJsonWebToken`.
- **Wiring check:** that integration test also confirms the profile service is actually registered. A unit test alone can't show that.
