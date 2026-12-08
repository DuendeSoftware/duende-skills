# `department` in userinfo but not in the id_token

This is most likely **by design**, not a bug in your profile service.

## Why
When a client uses the authorization code flow (response_type=`code`, an access token is issued), IdentityServer keeps the id_token small: it includes only `sub` + protocol claims, and identity resource claims (like your `department`) are returned from the userinfo endpoint instead. They go into the id_token only when:
- `Client.AlwaysIncludeUserClaimsInIdToken = true`, or
- no access token is issued (`response_type=id_token`).

Since userinfo returns `department`, your profile service, identity resource, and scope config are already fine.

## Diagnose first
1. Decode the id_token (jwt.io) — check if `department` is truly missing vs. dropped on the client.
2. Turn on logging for `Duende.IdentityServer` at Debug and log in your profile service:
   ```csharp
   _logger.LogDebug("Caller {caller}, requested {types}", context.Caller, string.Join(",", context.RequestedClaimTypes));
   ```
   or `context.LogProfileRequest(_logger)` / `context.LogIssuedClaims(_logger)`. For the id_token call (`ClaimsProviderIdentityToken`) you'll see `department` isn't requested.
3. Check that your profile service isn't filtering by `Caller` itself.
4. Check the client: ASP.NET Core OIDC handler with `GetClaimsFromUserInfoEndpoint = true` merges userinfo claims into the cookie principal; `ClaimActions` must map `department` (`options.ClaimActions.MapUniqueJsonKey("department", "department")`) or the handler will drop unmapped userinfo JSON keys. With `MapInboundClaims` on, names can also be remapped.

## Fixes (pick one)
**Client-side (recommended)** — keep tokens small, read from userinfo:
```csharp
options.GetClaimsFromUserInfoEndpoint = true;
options.ClaimActions.MapUniqueJsonKey("department", "department");
options.Scope.Add("org"); // the identity resource containing department
```
**Server-side** — force it into the id_token:
```csharp
new Client { ClientId = "web", AlwaysIncludeUserClaimsInIdToken = true, ... }
```
No need to rewrite the IProfileService.
