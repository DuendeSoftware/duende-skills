# How claims filtering works in Duende IdentityServer

## The principle: claims are opt-in by scope

IdentityServer doesn't put every claim your profile service produces into a token. For each token request it works out which claim types are requested, then your profile service supplies values for them.

```
client requests scopes ──► IdentityServer resolves resources
                              (IdentityResources, ApiScopes, ApiResources)
                                    │  union of their UserClaims
                                    ▼
               ProfileDataRequestContext.RequestedClaimTypes
                                    │
                     IProfileService.GetProfileDataAsync
                                    │  AddRequestedClaims(claims) filters
                                    ▼
                         context.IssuedClaims ──► token
```

## The pieces

**`UserClaims`.** A list of user claim types on each resource. Asking for a resource means asking for those claim types.

**`IdentityResource`.** A scope for the id_token and userinfo, such as `openid`, `profile`, `email`, or a custom one.
```csharp
new IdentityResource("department_info", ["department"], "Your department")
```
When the client requests `department_info`, `department` is requested for the id_token and userinfo.

**`ApiScope`.** A permission the client requests for access tokens. Its `UserClaims` are added to the access token whenever the scope is requested.
```csharp
new ApiScope("api1", "My API") { UserClaims = { "department" } }
```

**`ApiResource`.** A logical API (the audience) grouping one or more scopes. Its `UserClaims` are added whenever any of its scopes is requested (or the resource via a resource indicator), so the claims are tied to that API.
```csharp
new ApiResource("invoicing", "Invoicing API")
{
    Scopes = { "invoicing.read", "invoicing.write" },
    UserClaims = { "cost_center", "approval_limit" }
}
```

`RequestedClaimTypes` is the union of the `UserClaims` of every resolved resource. Identity resources feed the id_token and userinfo, and API scopes and resources feed the access token.

## `AddRequestedClaims` vs `IssuedClaims`

```csharp
public override async Task GetProfileDataAsync(ProfileDataRequestContext context)
{
    var user = await _users.FindBySubjectIdAsync(context.Subject.GetSubjectId());
    var claims = new[]
    {
        new Claim("name", user.DisplayName),
        new Claim("department", user.Department),
    };

    // Filters: only types in context.RequestedClaimTypes are added (respects consent)
    context.AddRequestedClaims(claims);

    // Bypasses filtering: always issued — use only for truly mandatory claims
    context.IssuedClaims.Add(new Claim("tenant_id", user.TenantId));
}
```

- `AddRequestedClaims(claims)` is roughly `IssuedClaims.AddRange(claims.Where(c => RequestedClaimTypes.Contains(c.Type)))`. It's the right default, because it respects scopes and user consent.
- `IssuedClaims.Add` / `AddRange` skips the filter. Use it sparingly, for claims that must always be present, such as `tenant_id`.

## Why your claim was missing

You emitted it with `AddRequestedClaims`, but no requested resource listed it in `UserClaims`, so it was filtered out. To fix it:

1. Add the claim type to `UserClaims` on an `ApiScope` or `ApiResource` (for access tokens) or an `IdentityResource` (for id_token and userinfo).
2. Make sure the client has that scope in `AllowedScopes`.
3. Make sure the client actually requests the scope.
4. Register your profile service with `AddProfileService<T>()`, after `AddTestUsers` if you use it.

## Other points

- **`Caller`** (`ClaimsProviderIdentityToken`, `ClaimsProviderAccessToken`, `UserInfoEndpoint`) lets you tailor claims to each token type.
- **The id_token is minimal by default.** Identity claims usually come from userinfo (`GetClaimsFromUserInfoEndpoint = true`) unless `AlwaysIncludeUserClaimsInIdToken = true`.
- **Client claims** (`Client.Claims`) don't go through `UserClaims` filtering. They are prefixed with `client_` by default.
- **Debug logging.** Turn on `Debug` for `Duende.IdentityServer` to see the requested and the issued claim types for each call.
