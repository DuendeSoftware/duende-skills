# What happens at logout vs. session expiry

## Interactive logout (end session endpoint / your Logout page)
When the user logs out of IdentityServer, it:
1. Deletes the authentication cookie and, with server-side sessions, removes the session record from the store.
2. Builds the logout context: the list of clients that took part in the session (`sid` plus client IDs).
3. Notifies clients:
   - **Front-channel**: renders iframes to each client's `FrontChannelLogoutUri` on the logged-out page.
   - **Back-channel**: POSTs a signed logout token to each client's `BackChannelLogoutUri`.
4. Redirects to the client's `post_logout_redirect_uri` if one was supplied and is valid.

By default logout does **not** revoke refresh tokens or reference tokens, and it doesn't touch consent. Tokens issued to clients stay valid until they expire, unless you revoke them yourself. You can do that through `ISessionManagementService.RemoveSessionsAsync` with `RevokeTokens = true`, through `IPersistedGrantService`, or with client-side revocation. Clients that set `RequireConsent` keep their consents.

## Server-side session expiry
When a server-side session expires and the cleanup job (`RemoveExpiredSessions`) removes it:
- The session record is deleted in batches.
- If `ExpiredSessionsTriggerBackchannelLogout` is on, clients in the session that have a `BackChannelLogoutUri` get a back-channel logout notification. Front-channel logout can't happen, because no browser is involved.
- Refresh tokens and reference tokens stay in the store. They are not deleted automatically.
  - With `CoordinateLifetimeWithUserSession` enabled, globally or per client, IdentityServer checks the session when a refresh token is used or a reference token is introspected. A missing session makes those requests fail, so the tokens become unusable.
  - Without coordination, refresh tokens keep working until their own lifetime ends, even though the user's session is gone.
- JWT access tokens can't be recalled. They stay valid until `exp`, so keep them short-lived.
- Clients that don't support back-channel logout keep their local session until their own cookie expires or they next talk to IdentityServer.

## Summary

| | Cookie/session | Front-channel | Back-channel | Refresh/reference tokens | Consent |
|---|---|---|---|---|---|
| User logout | removed | yes | yes | kept (unless revoked yourself) | kept |
| Session expiry | removed by cleanup job | no | if enabled | kept; blocked only with coordination | kept |
| `RemoveSessionsAsync` | configurable | no | configurable | configurable | configurable |
