# Why `context.Fail()` blocks your other handler

## What's wrong

In ASP.NET Core authorization, all handlers for a requirement run, and:

- **Several handlers for the same requirement work as OR.** If any one of them calls `Succeed(requirement)`, the requirement is met.
- **But `context.Fail()` is a hard veto.** Once any handler calls it, `context.HasFailed` is `true` and authorization is **denied, even if another handler called `Succeed`**.

Your `ScopeHandler` calls `Fail()` whenever the `api.read` scope is missing. So for a user who should get access through your other handler, for example a role-based one, `ScopeHandler` vetoes the decision and the request is denied.

(Also, by default `InvokeHandlersAfterFailure = true`, so the other handler still runs and may succeed. The result is still denied because of the earlier `Fail()`.)

## The fix: don't call Fail(). Only call Succeed when the check passes

If a handler doesn't call `Succeed`, it means "I have no opinion". If no handler succeeds, the requirement isn't met and access is denied anyway, so you keep the fail-closed behaviour without blocking the other handlers.

```csharp
using Microsoft.AspNetCore.Authorization;

public class ScopeHandler : AuthorizationHandler<ApiAccessRequirement>
{
    protected override Task HandleRequirementAsync(
        AuthorizationHandlerContext context, ApiAccessRequirement requirement)
    {
        // Supports array claims and space-delimited "scope" strings
        var hasScope = context.User.FindAll("scope")
            .SelectMany(c => c.Value.Split(' ', StringSplitOptions.RemoveEmptyEntries))
            .Contains("api.read");

        if (hasScope)
        {
            context.Succeed(requirement);
        }

        // No Fail(): let other handlers for ApiAccessRequirement have a chance
        return Task.CompletedTask;
    }
}
```

Make sure both handlers are registered:

```csharp
builder.Services.AddSingleton<IAuthorizationHandler, ScopeHandler>();
builder.Services.AddSingleton<IAuthorizationHandler, OtherAccessHandler>();

builder.Services.AddAuthorization(options =>
{
    options.AddPolicy("api-access", p => p.Requirements.Add(new ApiAccessRequirement()));
});

// ...
app.UseAuthentication();
app.UseAuthorization();
```

## When `Fail()` is the right choice

Use `context.Fail()` only when the decision **must** be denied no matter what any other handler says. Examples are a blocklisted or disabled account, a revoked tenant, or a token that was explicitly forbidden. In .NET 8 and later you can also pass a reason, `context.Fail(new AuthorizationFailureReason(this, "..."))`, which is useful for diagnostics.

## Remember the AND/OR rules
- **Several requirements in one policy:** all of them must pass (AND).
- **Several handlers for one requirement:** any one of them can pass it (OR), unless one of them calls `Fail()`.

If you actually wanted "scope **and** the other condition", don't rely on `Fail()`. Model them as two separate requirements in the policy.
