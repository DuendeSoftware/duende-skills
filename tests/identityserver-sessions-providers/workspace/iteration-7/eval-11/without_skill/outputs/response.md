# Why the session keeps extending, and a hard 8-hour cap

## Why it happens
Each time the user signs into another client, IdentityServer updates the authentication cookie to add that client to the session's client list. With server-side sessions, this also updates the session record. That re-issue resets the ticket's issue time and expiry, which acts like sliding expiration. The same happens when sliding expiration is on and the user stays active. With `CoordinateLifetimeWithUserSession`, refresh-token use also extends the session. So the session never hits its 8-hour limit as long as the user keeps touching clients.

The cookie lifetime describes how long the session stays idle. It doesn't fix a point in time from the original sign-in.

## Enforcing a hard 8-hour cap

### 1. Turn off sliding and set an absolute cookie lifetime

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.Authentication.CookieLifetime = TimeSpan.FromHours(8);
    options.Authentication.CookieSlidingExpiration = false;
})
```

### 2. Pin the expiry to the original authentication time

Server-side session renewal can still push `ExpiresUtc` forward. Enforce the cap against `auth_time` in the cookie validation:

```csharp
builder.Services.ConfigureApplicationCookie(o => { }); // if using ASP.NET Identity
builder.Services.PostConfigure<CookieAuthenticationOptions>(
    IdentityServerConstants.DefaultCookieAuthenticationScheme, o =>
{
    var inner = o.Events.OnValidatePrincipal;
    o.Events.OnValidatePrincipal = async ctx =>
    {
        await inner(ctx);
        var authTime = ctx.Principal?.FindFirst("auth_time")?.Value;
        if (authTime != null &&
            DateTimeOffset.FromUnixTimeSeconds(long.Parse(authTime)).AddHours(8) < DateTimeOffset.UtcNow)
        {
            ctx.RejectPrincipal();
            await ctx.HttpContext.SignOutAsync();
        }
    };
});
```

### 3. Make web.app require a fresh login after 8 hours

```csharp
new Client
{
    ClientId = "web.app",
    // ...
    UserSsoLifetime = 8 * 3600,           // reuse SSO only if auth_time < 8h ago, otherwise prompt for login

    AllowOfflineAccess = true,
    RefreshTokenExpiration = TokenExpiration.Absolute,
    AbsoluteRefreshTokenLifetime = 8 * 3600, // refresh tokens can't outlive 8h
    SlidingRefreshTokenLifetime = 0,
    RefreshTokenUsage = TokenUsage.OneTimeOnly,
    UpdateAccessTokenClaimsOnRefresh = true,

    CoordinateLifetimeWithUserSession = true // refresh fails once the server-side session is gone
}
```

- `UserSsoLifetime` makes the authorize endpoint force interactive login for web.app once more than 8 hours have passed since `auth_time`, even if the cookie is still valid.
- An absolute refresh-token lifetime of 8 hours stops a refresh token chain from keeping access going past the cap. Rotation (`OneTimeOnly`) keeps the original absolute expiry.
- `CoordinateLifetimeWithUserSession` ties refresh to the session. Once the session expires or is ended, refresh fails and the app must send the user back to sign in. Enable `ExpiredSessionsTriggerBackchannelLogout` so the app's local session is ended too.
- On the web.app side, also set its own cookie with `ExpireTimeSpan = 8h`, `SlidingExpiration = false`, so the client doesn't keep a stale local session.
