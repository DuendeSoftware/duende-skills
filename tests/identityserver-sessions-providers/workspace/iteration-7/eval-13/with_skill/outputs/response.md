# 30-minute inactivity plus a 12-hour hard maximum (IdentityServer 8.1)

## Sliding 30-minute inactivity window across all apps

```csharp
builder.Services.AddIdentityServer(options =>
    {
        options.Authentication.CookieLifetime = TimeSpan.FromMinutes(30);   // idle window
        options.Authentication.CookieSlidingExpiration = true;              // slide on activity
        options.Authentication.CoordinateClientLifetimesWithUserSession = true;
        options.ServerSideSessions.ExpiredSessionsTriggerBackchannelLogout = true;
    })
    .AddOperationalStore(/* EF */)
    .AddServerSideSessions();
```

If you use ASP.NET Identity, configure the lifetime with `ConfigureApplicationCookie(o => { o.ExpireTimeSpan = TimeSpan.FromMinutes(30); o.SlidingExpiration = true; })` instead.

Per client:
- **Short access tokens**, e.g. 5 minutes, well under 30. Each refresh counts as activity and extends the server-side session by its original duration.
- **Sliding refresh tokens**: `RefreshTokenExpiration = TokenExpiration.Sliding`, with `SlidingRefreshTokenLifetime` set to about 30 minutes.
- A `BackChannelLogoutUri` on every client, so each app ends its local session when IdentityServer's session expires.
- Clients must treat a failed refresh (`invalid_grant`) as the end of the session.

Caveats:
- When a token call extends the session, the browser cookie only catches up on the user's next IdentityServer request, and only if sliding is on and the cookie is persistent.
- JWT access tokens can't be revoked, so they stay valid for up to their own lifetime after the session ends.

## Is `UserSsoLifetime` plus an absolute refresh token enough for the hard cap?
**No, not on its own.** The two limits count from different starting points:
- `UserSsoLifetime = 43200` is measured from login (`auth_time`), and it's only checked at the authorize endpoint.
- `AbsoluteRefreshTokenLifetime` is measured from when *that* refresh token was issued.

If a client first authorizes at hour 11, it gets a refresh token that's valid until hour 23. Also, sliding sessions and cookie renewals (re-issued whenever the client list changes) keep extending the IdentityServer session.

To enforce a strict 12-hour limit from login, use `auth_time` + 12h as the deadline everywhere:
1. Set `UserSsoLifetime = 12 * 3600` on the clients, so `/authorize` requires interactive login after the deadline.
2. Add a custom token request validator (`ICustomTokenRequestValidator`) that rejects refresh requests after `auth_time` + 12h with `invalid_grant`, and limits `AccessTokenLifetime` to the time left.
3. On each client app, set the local cookie to expire at `auth_time` + 12h.
4. Optionally, also set `RefreshTokenExpiration` and `AbsoluteRefreshTokenLifetime` as an extra safeguard.

```csharp
public class HardCapValidator : ICustomTokenRequestValidator
{
    public Task ValidateAsync(CustomTokenRequestValidationContext ctx)
    {
        var r = ctx.Result.ValidatedRequest;
        var at = r.Subject?.FindFirst(JwtClaimTypes.AuthenticationTime)?.Value;
        if (at is null) return Task.CompletedTask;
        var remaining = DateTimeOffset.FromUnixTimeSeconds(long.Parse(at)).AddHours(12) - DateTimeOffset.UtcNow;
        if (remaining <= TimeSpan.Zero)
        {
            ctx.Result.IsError = true;
            ctx.Result.Error = "invalid_grant";
            return Task.CompletedTask;
        }
        r.AccessTokenLifetime = Math.Min(r.AccessTokenLifetime, (int)remaining.TotalSeconds);
        return Task.CompletedTask;
    }
}
// .AddCustomTokenRequestValidator<HardCapValidator>()
```

## 8.1 notes
- The EF store needs the `ServerSideSessions.Version` migration.
- Upgrade all nodes together; there is no rolling upgrade.
- With Duende Storage, expiry notifications follow `PurgeInterval`, which defaults to 60 minutes. Lower it if you need logout to happen close to the 30-minute mark.
