# Claims filtering in Duende IdentityServer

IdentityServer deliberately does **not** put every claim your profile service produces into tokens. It computes a set of *requested claim types* for each token and passes it to the profile service in `ProfileDataRequestContext.RequestedClaimTypes`.

## Where requested claim types come from
- **Identity token / userinfo**: `UserClaims` of each requested `IdentityResource` (e.g. `profile` → name, family_name…; `email` → email, email_verified).
- **Access token**: union of
  - `ApiScope.UserClaims` for each requested scope, and
  - `ApiResource.UserClaims` for every API resource that contains a requested scope (`ApiResource.Scopes`).

So `ApiScope` claims are scope-specific; `ApiResource` claims apply whenever any scope of that API is requested — useful when the API always needs a claim (e.g. `role`).

## `AddRequestedClaims`
```csharp
context.AddRequestedClaims(claims);
```
is a helper that adds only claims whose `Type` is in `RequestedClaimTypes` to `context.IssuedClaims`. That's why your claim disappears: nothing declared it, so it's filtered.

Adding directly to `context.IssuedClaims.Add(...)` bypasses filtering — the claim is emitted always (for every caller: id_token, access token, userinfo). Use sparingly; check `context.Caller` if doing so.

## Example
```csharp
new IdentityResource("org", ["department"]);                 // department in id_token/userinfo when "org" requested
new ApiScope("invoice.read", ["department"]);               // department in AT when invoice.read requested
new ApiResource("invoice-api") { Scopes = { "invoice.read", "invoice.write" }, UserClaims = { "role" } }; // role whenever any invoice scope requested
```
```csharp
public async Task GetProfileDataAsync(ProfileDataRequestContext ctx)
{
    var user = await _repo.FindAsync(ctx.Subject.GetSubjectId());
    ctx.AddRequestedClaims([ new("department", user.Department), .. user.Roles.Select(r => new Claim("role", r)) ]);
}
```

## Other things
- Protocol claims (`sub`, `client_id`, `scope`, `aud`, `iss`, `exp`, `jti`, `sid`, `auth_time`, `idp`, `amr`) are added by IdentityServer itself, not by the profile service.
- Identity resource claims go to the id_token only if `AlwaysIncludeUserClaimsInIdToken = true` or no access token is issued (implicit `id_token` only); otherwise via userinfo.
- `ApiResource`s must be registered (`AddInMemoryApiResources`) and the client must request the scope.
- Client credentials: no user, profile service not called; use `Client.Claims`.
- Claims can be dropped from JWTs if they're protocol-reserved names (filtered by `FilterClaims` in the default claims service).
