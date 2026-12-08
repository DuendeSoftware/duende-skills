# Why `context.Fail()` blocks other handlers

## What's wrong

When a requirement has multiple handlers, ASP.NET Core runs all of them, and the result is:

- Requirement succeeds if **at least one** handler calls `Succeed(requirement)` **and no handler calls `Fail()`**.
- `context.Fail()` is a hard veto: it marks the whole authorization as failed, regardless of what other handlers did. (By default `InvokeHandlersAfterFailure = true`, so the other handlers still run, but their `Succeed` can't override the failure.)

So your `ScopeHandler` calling `Fail()` when the scope is missing guarantees denial even when your other handler (e.g. a role-based one) succeeds — you've turned an OR into an AND.

## Fix

Don't call `Fail()` just because *this* handler's condition isn't met. Simply do nothing:

```csharp
public class ScopeHandler : AuthorizationHandler<ApiAccessRequirement>
{
    protected override Task HandleRequirementAsync(
        AuthorizationHandlerContext context, ApiAccessRequirement requirement)
    {
        if (context.User.HasClaim("scope", "api.read"))
        {
            context.Succeed(requirement);
        }
        // else: don't call Fail() — let other handlers have a chance.
        return Task.CompletedTask;
    }
}
```

If no handler succeeds, the requirement remains unmet and access is denied anyway, so there's no security loss.

Register both handlers:

```csharp
builder.Services.AddSingleton<IAuthorizationHandler, ScopeHandler>();
builder.Services.AddSingleton<IAuthorizationHandler, OtherApiAccessHandler>();

builder.Services.AddAuthorizationBuilder()
    .AddPolicy("ApiAccess", p => p.AddRequirements(new ApiAccessRequirement()));
```

## When to use `Fail()`

Only for an explicit, must-deny condition that should override any other grant (e.g. account disabled, token revoked, tenant blocked). Prefer `context.Fail(new AuthorizationFailureReason(this, "..."))` for diagnostics.

## Bonus: scope format

`HasClaim("scope", "api.read")` only works if scopes arrive as separate claims (Duende IdentityServer's default JSON array). If your issuer sends one space-delimited string, split it:

```csharp
var hasScope = context.User.FindAll("scope")
    .SelectMany(c => c.Value.Split(' ', StringSplitOptions.RemoveEmptyEntries))
    .Contains("api.read");
```

Also set `MapInboundClaims = false` on the JWT bearer options so the claim type stays `scope`.
