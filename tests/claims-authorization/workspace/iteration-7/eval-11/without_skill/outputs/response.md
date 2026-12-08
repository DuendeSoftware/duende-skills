# Stale role claims after refresh token redemption

## Default behavior
`Client.UpdateAccessTokenClaimsOnRefresh` defaults to **false**. When a refresh token is redeemed, IdentityServer builds the new access token from the claims snapshot stored with the refresh token at original issuance — the profile service's `GetProfileDataAsync` is not re-run for claims. (It does call `IsActiveAsync`, so a disabled user is rejected.) Hence removed roles persist until the user re-authenticates.

## Fix
```csharp
new Client
{
    ClientId = "interactive",
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    ClientSecrets = { new Secret("secret".Sha256()) },
    RedirectUris = { "https://localhost:5002/signin-oidc" },
    PostLogoutRedirectUris = { "https://localhost:5002/signout-callback-oidc" },
    AllowOfflineAccess = true,
    AllowedScopes = { "openid", "profile", "email", "api1", "offline_access" },

    UpdateAccessTokenClaimsOnRefresh = true,          // re-run IProfileService on refresh
    RefreshTokenUsage = TokenUsage.OneTimeOnly,        // rotation
    AccessTokenLifetime = 300                          // short-lived ATs limit staleness
}
```
On refresh, the profile service is called with `Caller == "ClaimsProviderAccessToken"` and `ValidatedRequest.GrantType == "refresh_token"` — make sure it reads roles from the database (not from `context.Subject`, which is the original session principal):

```csharp
public async Task GetProfileDataAsync(ProfileDataRequestContext context)
{
    var sub = context.Subject.GetSubjectId();
    var roles = await _roles.GetRolesAsync(sub); // current data
    context.AddRequestedClaims(roles.Select(r => new Claim("role", r)));
}

public async Task IsActiveAsync(IsActiveContext context)
    => context.IsActive = await _users.IsActiveAsync(context.Subject.GetSubjectId());
```
Ensure `role` is in the `UserClaims` of `api1` (ApiScope or ApiResource), and add a profile service registration after `AddTestUsers`.

## Further options
- Already-issued access tokens stay valid until expiry — keep `AccessTokenLifetime` short, or use reference tokens + introspection for immediate revocation.
- On a role removal you can also revoke the user's refresh tokens/grants (`IPersistedGrantService.RemoveAllGrantsAsync(sub)`) to force re-login.
- `IsActiveAsync` returning false makes refresh fail entirely (useful for disabled users).
