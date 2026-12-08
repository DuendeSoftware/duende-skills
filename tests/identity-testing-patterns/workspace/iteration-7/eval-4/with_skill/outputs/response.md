# Unit testing `MinimumAgeHandler` directly

You don't need a web host for this. Build a `ClaimsPrincipal` with the claims you want, wrap it and the requirement in an `AuthorizationHandlerContext`, call `HandleAsync`, and then check `context.HasSucceeded`.

## The requirement and handler being tested

This is a typical shape. If your handler differs, adjust the tests to match.

```csharp
using System.Globalization;
using Microsoft.AspNetCore.Authorization;

public sealed class MinimumAgeRequirement(int minimumAge) : IAuthorizationRequirement
{
    public int MinimumAge { get; } = minimumAge;
}

public sealed class MinimumAgeHandler(TimeProvider? timeProvider = null)
    : AuthorizationHandler<MinimumAgeRequirement>
{
    private readonly TimeProvider _time = timeProvider ?? TimeProvider.System;

    protected override Task HandleRequirementAsync(
        AuthorizationHandlerContext context, MinimumAgeRequirement requirement)
    {
        var claim = context.User.FindFirst("birthdate");
        if (claim is null ||
            !DateOnly.TryParseExact(claim.Value, "yyyy-MM-dd", CultureInfo.InvariantCulture,
                DateTimeStyles.None, out var birthDate))
            return Task.CompletedTask; // no claim or bad format: not satisfied

        var today = DateOnly.FromDateTime(_time.GetUtcNow().UtcDateTime);
        var age = today.Year - birthDate.Year;
        if (birthDate > today.AddYears(-age)) age--;

        if (age >= requirement.MinimumAge)
            context.Succeed(requirement);

        return Task.CompletedTask;
    }
}
```

`"birthdate"` is the OIDC standard claim name (`JwtClaimTypes.BirthDate`).

## Tests (xUnit)

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.Extensions.Time.Testing; // Microsoft.Extensions.TimeProvider.Testing

public class MinimumAgeHandlerTests
{
    private static readonly FakeTimeProvider Clock =
        new(new DateTimeOffset(2026, 6, 15, 12, 0, 0, TimeSpan.Zero));

    private readonly MinimumAgeHandler _sut = new(Clock);

    private static ClaimsPrincipal UserWithBirthDate(string? birthDate)
    {
        var claims = birthDate is null ? [] : new[] { new Claim("birthdate", birthDate) };
        // The authenticationType ("Bearer") makes the identity authenticated
        return new ClaimsPrincipal(new ClaimsIdentity(claims, "Bearer"));
    }

    private async Task<AuthorizationHandlerContext> Evaluate(ClaimsPrincipal user, int minAge = 18)
    {
        var requirement = new MinimumAgeRequirement(minAge);
        var context = new AuthorizationHandlerContext([requirement], user, resource: null);
        await _sut.HandleAsync(context);
        return context;
    }

    [Fact]
    public async Task UserOldEnough_Succeeds()
    {
        var context = await Evaluate(UserWithBirthDate("1990-01-01"));

        Assert.True(context.HasSucceeded);
        Assert.Empty(context.PendingRequirements);
    }

    [Fact]
    public async Task UserTooYoung_DoesNotSucceed()
    {
        var context = await Evaluate(UserWithBirthDate("2016-01-01")); // 10 years old

        Assert.False(context.HasSucceeded);
        Assert.False(context.HasFailed); // the handler doesn't call Fail(), it just doesn't succeed
        Assert.Single(context.PendingRequirements);
    }

    [Theory]
    [InlineData("2008-06-15", true)]   // turns 18 today
    [InlineData("2008-06-16", false)]  // turns 18 tomorrow
    public async Task BirthdayBoundary(string birthDate, bool expected)
    {
        var context = await Evaluate(UserWithBirthDate(birthDate));
        Assert.Equal(expected, context.HasSucceeded);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("not-a-date")]
    public async Task MissingOrInvalidClaim_DoesNotSucceed(string? birthDate)
    {
        var context = await Evaluate(UserWithBirthDate(birthDate));
        Assert.False(context.HasSucceeded);
    }
}
```

## Notes

- **Fixed clock:** inject a `TimeProvider` (or another clock abstraction) into the handler, so the tests stay correct as real time moves on. If you can't change the handler, compute dates relative to now instead, for example `DateTime.UtcNow.AddYears(-10).ToString("yyyy-MM-dd")` for "too young".
- **Succeed vs. fail:** `HasSucceeded == false` with the requirement still pending is the normal "not satisfied" result. Assert `HasFailed` only if your handler explicitly calls `context.Fail()`.
- **Integration check:** to confirm the handler is wired up (registered with `AddSingleton<IAuthorizationHandler, MinimumAgeHandler>()` plus a policy), add an integration test with `WebApplicationFactory` and a `TestAuthHandler`. Expect 403 for an underage user and 200 for an adult.
