# Why `department` never reaches the access token

IdentityServer only puts a user claim into an access token if its type is **requested**. The requested claim types for an access token are the union of `UserClaims` on the requested `ApiScope`s and on the `ApiResource`s those scopes belong to. Your `api1` scope has no `UserClaims`, so `context.RequestedClaimTypes` is empty and `context.AddRequestedClaims(...)` filters `department` out.

## Fix
```csharp
public static IEnumerable<ApiScope> ApiScopes =>
[
    new ApiScope("api1", "My API", userClaims: ["department"])
];
```
or with an API resource:
```csharp
new ApiResource("api1-resource") { Scopes = { "api1" }, UserClaims = { "department" } }
```
(registered via `.AddInMemoryApiResources(...)`).

## Also check
1. **Your profile service is actually registered** — `.AddTestUsers()` registers `TestUserProfileService`; call `.AddProfileService<MyProfileService>()` *after* it.
2. **The client requests `api1`** in the authorize/token request (not just in `AllowedScopes`).
3. **Not client credentials** — the profile service isn't called for M2M tokens (no user).
4. **Caller context**: for the access token, `context.Caller == "ClaimsProviderAccessToken"`; make sure you aren't skipping it.
5. If you add directly to `context.IssuedClaims` it bypasses filtering — fine for always-on claims, but declaring the claim is the cleaner approach.
6. Get a fresh token (re-login) after config changes; refresh tokens may carry old state.

Profile service sketch:
```csharp
public async Task GetProfileDataAsync(ProfileDataRequestContext context)
{
    var user = await _users.FindAsync(context.Subject.GetSubjectId());
    context.AddRequestedClaims([new Claim("department", user.Department)]);
}
```
