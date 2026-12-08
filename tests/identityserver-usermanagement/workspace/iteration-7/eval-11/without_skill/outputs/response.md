# Disabling a user: effect on sessions and refresh tokens

## What happens
- Disabling sets the account inactive in User Management. **New logins fail.**
- **Existing IdentityServer session cookie**: not automatically deleted; the user stays "logged in" at IdentityServer until the cookie expires unless something checks.
- **Refresh tokens**: on refresh, IdentityServer calls `IProfileService.IsActiveAsync`. If the profile service reports the user inactive, the refresh fails (`invalid_grant`). So refresh tokens stop working at next use — but they are not deleted from the store.
- **Access tokens** already issued (JWT) remain valid until expiry. Use short lifetimes or reference tokens + introspection (which also calls `IsActiveAsync`).
- Client app cookies remain until they refresh/re-validate.

## Making it permanent / immediate
1. Ensure `IsActiveAsync` returns false for disabled users (User Management's profile integration should do this; verify).
2. Revoke persisted grants and end server-side sessions:
```csharp
public class DisableUserService(
    IUserStore users,
    IPersistedGrantService grants,
    ISessionManagementService sessions)
{
    public async Task DisableAsync(string subjectId)
    {
        await users.DisableAsync(subjectId);
        await grants.RemoveAllGrantsAsync(subjectId);         // refresh tokens, consents, codes
        await sessions.RemoveSessionsAsync(new RemoveSessionsContext
        {
            SubjectId = subjectId,
            RevokeTokens = true,
            RevokeConsents = true,
            SendBackchannelLogoutNotification = true
        });
    }
}
```
3. Enable server-side sessions (`.AddServerSideSessions()`) so sessions can be terminated and back-channel logout notifies clients.
4. Configure clients with `BackChannelLogoutUri` so apps drop their cookies.
5. Keep access token lifetime short, or use reference tokens.
6. "Permanent" = keep disabled (or delete the user), and if users are provisioned via SCIM/IdP, disable there too or the sync may re-enable them.
