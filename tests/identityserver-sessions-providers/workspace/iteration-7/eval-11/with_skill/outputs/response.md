# Why the cookie keeps extending, and how to cap it at 8 hours

## Why it happens
With server-side sessions, IdentityServer tracks which clients the user has signed into inside the session. Whenever that **client list changes**, for example when the user signs into `spa.bff` after `web.app`, IdentityServer calls `SignInAsync` again to update the ticket. That **re-issues the cookie and resets its expiration** from that moment. Without server-side sessions, the expiration is set once at login.

Coordinated lifetimes (`CoordinateLifetimeWithUserSession`) add a second effect. Refresh, userinfo and introspection calls extend the server-side session by its original duration. So `CookieLifetime = 8h` is an 8-hour lifetime that keeps getting renewed, not a hard limit.

## Enforcing a hard 8-hour cap on `web.app`

```csharp
new Client
{
    ClientId = "web.app",
    // ... existing settings
    AllowOfflineAccess = true,
    AccessTokenLifetime = 3600,
    RefreshTokenUsage = TokenUsage.OneTimeOnly,

    // Force interactive re-auth when auth_time is older than 8h,
    // no matter how often the cookie was renewed (checked at /authorize)
    UserSsoLifetime = 8 * 3600,

    // Refresh tokens cannot extend beyond 8h from issuance
    RefreshTokenExpiration = TokenExpiration.Absolute,
    AbsoluteRefreshTokenLifetime = 8 * 3600,
}
```

`UserSsoLifetime` and `AbsoluteRefreshTokenLifetime` count from different starting points. `UserSsoLifetime` counts from the login (`auth_time`) and is only checked at `/authorize`. The refresh token's lifetime counts from when *it* was issued. Suppose the user logged in at hour 0 and `web.app` first authorized at hour 7: its refresh token would still work until hour 15. So these two settings together **do not** give a strict limit measured from login. To get one, enforce `auth_time` + 8h as a deadline:

```csharp
public class AuthTimeCapValidator : ICustomTokenRequestValidator
{
    private static readonly TimeSpan Max = TimeSpan.FromHours(8);

    public Task ValidateAsync(CustomTokenRequestValidationContext context)
    {
        var req = context.Result.ValidatedRequest;
        if (req.Client.ClientId != "web.app") return Task.CompletedTask;

        var authTime = req.Subject?.FindFirst(JwtClaimTypes.AuthenticationTime)?.Value;
        if (authTime != null)
        {
            var deadline = DateTimeOffset.FromUnixTimeSeconds(long.Parse(authTime)).Add(Max);
            var remaining = deadline - DateTimeOffset.UtcNow;
            if (remaining <= TimeSpan.Zero)
            {
                context.Result.IsError = true;
                context.Result.Error = OidcConstants.TokenErrors.InvalidGrant;
                context.Result.ErrorDescription = "Session exceeded maximum lifetime";
                return Task.CompletedTask;
            }
            // Don't let the access token outlive the deadline
            req.AccessTokenLifetime = Math.Min(req.AccessTokenLifetime, (int)remaining.TotalSeconds);
        }
        return Task.CompletedTask;
    }
}

builder.Services.AddIdentityServer(/* ... */)
    // ...
    .AddCustomTokenRequestValidator<AuthTimeCapValidator>();
```

On the `web.app` side, set the local cookie to expire at the same deadline: `auth_time` + 8h, with `SlidingExpiration = false`. When a refresh fails with `invalid_grant`, treat it as the end of the session and send the user through a new login. Combined with `UserSsoLifetime`, that forces them to authenticate interactively again.

Also consider:
- Setting `options.Authentication.CookieSlidingExpiration = false` (the default), so ordinary requests don't slide the cookie.
- Setting `CookieLifetime` to 8 hours.

Remember that JWT access tokens can't be revoked, so keep them short or cap them at the time remaining, as the validator above does.
