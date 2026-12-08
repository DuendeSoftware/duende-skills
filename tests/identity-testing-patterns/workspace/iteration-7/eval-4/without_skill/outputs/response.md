# Unit testing MinimumAgeHandler

Authorization handlers are plain classes. To test one, build an `AuthorizationHandlerContext` and call `HandleAsync`. No host or DI container is needed.

## Handler (for reference)

```csharp
using Microsoft.AspNetCore.Authorization;

public class MinimumAgeRequirement : IAuthorizationRequirement
{
    public MinimumAgeRequirement(int minimumAge) => MinimumAge = minimumAge;
    public int MinimumAge { get; }
}

public class MinimumAgeHandler : AuthorizationHandler<MinimumAgeRequirement>
{
    private readonly TimeProvider _time;
    public MinimumAgeHandler(TimeProvider? time = null) => _time = time ?? TimeProvider.System;

    protected override Task HandleRequirementAsync(AuthorizationHandlerContext context, MinimumAgeRequirement requirement)
    {
        var claim = context.User.FindFirst("birthdate");
        if (claim is null || !DateOnly.TryParse(claim.Value, out var birthDate))
            return Task.CompletedTask;

        var today = DateOnly.FromDateTime(_time.GetUtcNow().UtcDateTime);
        var age = today.Year - birthDate.Year;
        if (birthDate > today.AddYears(-age)) age--;

        if (age >= requirement.MinimumAge)
            context.Succeed(requirement);

        return Task.CompletedTask;
    }
}
```

Inject `TimeProvider` so the tests don't depend on today's date. `Microsoft.Extensions.TimeProvider.Testing` provides `FakeTimeProvider`.

## Tests (xUnit)

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.Extensions.Time.Testing;

public class MinimumAgeHandlerTests
{
    private static readonly DateTimeOffset Now = new(2026, 6, 15, 0, 0, 0, TimeSpan.Zero);

    private static ClaimsPrincipal User(params Claim[] claims) =>
        new(new ClaimsIdentity(claims, authenticationType: "Test"));

    private static async Task<AuthorizationHandlerContext> Evaluate(ClaimsPrincipal user, int minimumAge = 18)
    {
        var requirement = new MinimumAgeRequirement(minimumAge);
        var context = new AuthorizationHandlerContext(new[] { requirement }, user, resource: null);
        var handler = new MinimumAgeHandler(new FakeTimeProvider(Now));
        await handler.HandleAsync(context);
        return context;
    }

    [Fact]
    public async Task User_old_enough_succeeds()
    {
        var context = await Evaluate(User(new Claim("birthdate", "1990-01-01")));
        Assert.True(context.HasSucceeded);
    }

    [Fact]
    public async Task User_too_young_does_not_succeed()
    {
        var context = await Evaluate(User(new Claim("birthdate", "2015-01-01")));
        Assert.False(context.HasSucceeded);
        Assert.False(context.HasFailed); // handler did not call Fail(); other handlers could still succeed
    }

    [Theory]
    [InlineData("2008-06-15", true)]   // exactly 18 today
    [InlineData("2008-06-16", false)]  // 18 tomorrow
    public async Task Boundary_cases(string birthdate, bool expected)
    {
        var context = await Evaluate(User(new Claim("birthdate", birthdate)));
        Assert.Equal(expected, context.HasSucceeded);
    }

    [Fact]
    public async Task Missing_claim_does_not_succeed()
    {
        var context = await Evaluate(User());
        Assert.False(context.HasSucceeded);
    }

    [Fact]
    public async Task Invalid_claim_does_not_succeed()
    {
        var context = await Evaluate(User(new Claim("birthdate", "not-a-date")));
        Assert.False(context.HasSucceeded);
    }
}
```

## Optional: test through the real IAuthorizationService

This checks that the policy is wired up correctly, still without a web host:

```csharp
using Microsoft.Extensions.DependencyInjection;

[Fact]
public async Task Policy_evaluation_via_authorization_service()
{
    var services = new ServiceCollection()
        .AddLogging()
        .AddSingleton<TimeProvider>(new FakeTimeProvider(new DateTimeOffset(2026, 6, 15, 0, 0, 0, TimeSpan.Zero)))
        .AddSingleton<IAuthorizationHandler, MinimumAgeHandler>()
        .AddAuthorizationCore(o => o.AddPolicy("Over18", p => p.AddRequirements(new MinimumAgeRequirement(18))))
        .BuildServiceProvider();

    var auth = services.GetRequiredService<IAuthorizationService>();
    var adult = new ClaimsPrincipal(new ClaimsIdentity(new[] { new Claim("birthdate", "1990-01-01") }, "Test"));
    var child = new ClaimsPrincipal(new ClaimsIdentity(new[] { new Claim("birthdate", "2020-01-01") }, "Test"));

    Assert.True((await auth.AuthorizeAsync(adult, "Over18")).Succeeded);
    Assert.False((await auth.AuthorizeAsync(child, "Over18")).Succeeded);
}
```

To make this test work, change the handler's constructor to take a required `TimeProvider`, which DI can resolve, instead of the optional parameter.
