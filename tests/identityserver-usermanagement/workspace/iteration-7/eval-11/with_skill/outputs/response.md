# What disabling a user does (IdentityServer 8.1 User Management)

Deactivation goes through `IUserAdmin.TrySetIsActiveAsync(subjectId, false, ct)`. A SCIM `active: false` does the same.

## What happens
- **New sign-ins are blocked.** An inactive user can't authenticate with any authenticator (OTP, passkey, TOTP, password, external).
- **`IsActiveAsync` returns false.** `UserManagementProfileService.IsActiveAsync` reports the user as inactive, so IdentityServer refuses to:
  - redeem **refresh tokens** (the refresh-token grant fails),
  - serve the **userinfo** endpoint, and
  - issue tokens in flows that call `IsActiveAsync`.

## What does NOT happen
- **Existing sessions are not ended.** The IdentityServer auth cookie and the clients' cookies stay valid. IdentityServer checks `IsActiveAsync` on authorize requests that reuse the session, but client apps keep their own sessions until they expire or refresh.
- **Grants are not revoked.** Refresh tokens, consents and reference tokens stay in the persisted grant store. They are only *refused* while the user is inactive.
- **Already-issued JWT access tokens stay valid** until they expire. APIs don't call back to IdentityServer, so keep access-token lifetimes short.
- **Reactivation restores everything.** `TrySetIsActiveAsync(..., true)` makes any unexpired refresh tokens work again.

## Making it permanent
```csharp
public class UserOffboarding(
    IUserAdmin userAdmin,
    IPersistedGrantService grants,
    ISessionManagementService sessions)   // requires server-side sessions
{
    public async Task DisablePermanentlyAsync(UserSubjectId subjectId, CancellationToken ct)
    {
        // 1. Block sign-in and token refresh
        await userAdmin.TrySetIsActiveAsync(subjectId, false, ct);

        // 2. Remove all grants (refresh tokens, reference tokens, consents), so reactivation doesn't revive them
        await grants.RemoveAllGrantsAsync(subjectId.ToString());

        // 3. End sessions everywhere, with back-channel logout to clients
        await sessions.RemoveSessionsAsync(new RemoveSessionsContext
        {
            SubjectId = subjectId.ToString(),
            RevokeTokens = true,
            RevokeConsents = true,
            SendBackchannelLogoutNotification = true
        }, ct);
    }
}
```

What you need for this:
- **Server-side sessions** (`.AddServerSideSessions()`), so IdentityServer can find and end the user's sessions.
- Clients with a **`BackChannelLogoutUri`**, so they drop their local cookies.
- **Short access-token lifetimes**, or reference tokens plus introspection, so APIs stop accepting tokens quickly.

If the account should never come back, **delete the user** (`IUserAdmin` delete, which cascades to profile and authenticators) after revoking grants and sessions. Or keep the user inactive and also remove their authenticators, so a later reactivation can't let them back in silently. If you use SCIM, note that a PUT without `active` reactivates the user, so make sure the directory sends `active: false`, or remove the user there.
