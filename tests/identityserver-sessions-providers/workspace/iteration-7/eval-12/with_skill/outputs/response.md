# What logout and session expiry clean up

## Explicit logout (`SignOutAsync` at IdentityServer)

| Artifact | Default at logout | How to clean it up |
|---|---|---|
| IdentityServer cookie | **Removed** | — |
| Server-side session record | **Removed** automatically when server-side sessions are enabled | — |
| External IdP session (Google, Entra…) | **Not** signed out | Trigger the external sign-out flow |
| Client application sessions | Not cleaned up unless notified | Front-channel or back-channel logout. Back-channel goes to clients with a `BackChannelLogoutUri`. |
| Refresh tokens and reference access tokens | **Kept** | Turn on `Client.CoordinateLifetimeWithUserSession = true`, or the global `options.Authentication.CoordinateClientLifetimesWithUserSession`. A client's own setting overrides the global one. This doesn't need server-side sessions. |
| JWT access tokens | Never revoked; they expire on their own | Keep them short-lived |
| Consents and other grants | **Kept** (coordination doesn't revoke consents) | `ISessionManagementService.RemoveSessionsAsync` or `IPersistedGrantService` |
| BFF session and refresh token | The BFF revokes its refresh token by default on BFF logout | — |

So a plain logout ends the SSO session but does not revoke tokens unless you turn on lifetime coordination.

## Server-side session *expiry* (no logout)
When the session times out, the record stays in the store until the **cleanup job** finds it. The job runs every 10 minutes by default, in batches of 100, with `RemoveExpiredSessions = true`. Then:
- **Clients with a coordinated lifetime** (per-client or global setting): their refresh tokens, reference tokens, authorization codes and CIBA requests are revoked, and they get a **back-channel logout notification**. This happens whether or not `ExpiredSessionsTriggerBackchannelLogout` is set.
- **Other clients in the session**: their tokens are **not** revoked. They get a back-channel logout only if `options.ServerSideSessions.ExpiredSessionsTriggerBackchannelLogout = true`, which defaults to `false`.
- **JWT access tokens** stay valid until they expire.
- With **Duende Storage** (8.1), its own purge (`StoragePurgeOptions.PurgeInterval`, default 60 minutes) deletes expired sessions instead of the cleanup job. IdentityServer then revokes tokens and sends notifications, so notifications can arrive up to about an hour late.

## Related behaviour
- If a coordinated client uses a refresh token, userinfo or introspection with a `sid` after the session is gone, the request fails with `invalid_grant`. While the session still exists, the same calls extend it.
- **Admin termination** (`ISessionManagementService.RemoveSessionsAsync`) removes the session, revokes tokens, revokes consents and sends back-channel logout by default. Each step can be switched off.
- **Session replacement** (a session key reused by another user) is not a logout. In 8.1 it revokes only the grants of coordinated clients, plus grants of clients that no longer exist. It doesn't send back-channel logout.
