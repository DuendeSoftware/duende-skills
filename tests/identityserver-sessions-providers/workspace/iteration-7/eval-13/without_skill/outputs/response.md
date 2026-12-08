# 30-minute idle timeout + 12-hour hard cap (IdentityServer 8.1, server-side sessions)

## Idle timeout (30 minutes)

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.Authentication.CookieLifetime = TimeSpan.FromMinutes(30);
    options.Authentication.CookieSlidingExpiration = true;

    // Client activity (refresh, introspection) counts as activity and slides the session
    options.Authentication.CoordinateClientLifetimesWithUserSession = true;

    options.ServerSideSessions.RemoveExpiredSessions = true;
    options.ServerSideSessions.ExpiredSessionsTriggerBackchannelLogout = true;
})
.AddServerSideSessions(); // with a persistent store
```

Give clients short access tokens, for example 5 minutes, so their activity shows up at IdentityServer through refresh. Give every client a `BackChannelLogoutUri` so all apps are signed out when the session expires.

## Hard 12-hour cap: is `UserSsoLifetime` + absolute refresh token enough?

**No, not on its own.**

- `UserSsoLifetime = 43200` is checked only at the **authorize endpoint**. It forces a new login when a client starts a new authorization request after 12 hours. It doesn't end the existing session, it doesn't stop sliding, and it doesn't trigger logout in apps that are already signed in.
- `RefreshTokenExpiration = Absolute` with `AbsoluteRefreshTokenLifetime = 43200` caps how long a client can refresh. It counts from token issuance, though, and a new sign-in into a client issues a fresh refresh token. It also does nothing about the IdentityServer cookie or the server-side session, which keep sliding as long as the user is active.
- A sliding cookie keeps renewing indefinitely, so the IdentityServer session itself has no ceiling.

To get a real hard cap, add an absolute check on the IdentityServer session itself, based on `auth_time`:

```csharp
builder.Services.PostConfigure<CookieAuthenticationOptions>(
    IdentityServerConstants.DefaultCookieAuthenticationScheme, o =>
{
    var prev = o.Events.OnValidatePrincipal;
    o.Events.OnValidatePrincipal = async ctx =>
    {
        await prev(ctx);
        var at = ctx.Principal?.FindFirst("auth_time")?.Value;
        if (at != null && DateTimeOffset.FromUnixTimeSeconds(long.Parse(at)).AddHours(12) <= DateTimeOffset.UtcNow)
        {
            ctx.RejectPrincipal();
            await ctx.HttpContext.SignOutAsync(IdentityServerConstants.DefaultCookieAuthenticationScheme);
        }
    };
});
```

You can also cap the expiry when the session is renewed, by never letting `ExpiresUtc` go past `IssuedUtc` of the original sign-in plus 12 hours, through a custom session store or `OnValidatePrincipal` that clamps `ctx.Properties.ExpiresUtc`. For an admin-driven cutoff, a background job can call `ISessionManagementService.RemoveSessionsAsync` for sessions where `Created + 12h < now`, with `SendBackchannelLogoutNotification = true` and `RevokeTokens = true`. That ends the sessions in every app.

Combine it like this:
- The cookie slides for 30 minutes (idle).
- The `auth_time` or `Created` check enforces 12 hours on the IdentityServer session, plus back-channel logout and token revocation.
- `UserSsoLifetime = 43200` and absolute refresh-token lifetimes of at most 12 hours on clients serve as defense in depth.
- Client app cookies should not outlive the IdentityServer session.
