# Common causes of 401 with JWT bearer + IdentityServer

First, turn on diagnostics:
```csharp
options.Events = new JwtBearerEvents
{
    OnAuthenticationFailed = ctx => { logger.LogError(ctx.Exception, "JWT failed"); return Task.CompletedTask; },
    OnChallenge = ctx => { logger.LogWarning("Challenge: {e} {d}", ctx.Error, ctx.ErrorDescription); return Task.CompletedTask; }
};
```
and set `"Microsoft.AspNetCore.Authentication": "Debug"` logging. The `WWW-Authenticate` response header also often contains `error_description`.

## Pitfalls
1. **Audience mismatch** – `aud` must contain the `Audience` you configured. IdentityServer only emits `aud = api1` if an `ApiResource("api1")` contains the requested scope. If you only defined `ApiScope`s, there's no audience → either add an ApiResource or set `ValidateAudience = false` and check scope instead.
2. **Issuer mismatch** – `Authority` must exactly match `iss` (scheme, host, port, trailing slash, casing). Proxies/containers often cause `http://` vs `https://` or internal vs external hostnames. Set `IssuerUri` in IdentityServer or fix forwarded headers.
3. **Signing key can't be fetched** – the API can't reach `/.well-known/openid-configuration` or JWKS (network, TLS cert trust, `RequireHttpsMetadata` with http). Key rotation without published keys also causes `IDX10503/IDX10500`.
4. **Token type** – `ValidTypes = at+jwt` rejects id tokens; make sure you're sending the access token, not the id_token.
5. **Expired / clock skew** – check `exp`/`nbf` and server clocks.
6. **Middleware order** – `UseAuthentication()` must be before `UseAuthorization()`, both after `UseRouting()`.
7. **Wrong default scheme** – `AddAuthentication()` without a default scheme, or endpoint requires a different scheme name than registered.
8. **Claim mapping** – default `MapInboundClaims = true` renames `sub`, `role`, etc.; policies on `scope`/`role` then fail (that's usually 403, but sometimes surfaces as 401 with fallback policies). Set `MapInboundClaims = false` and `NameClaimType`/`RoleClaimType`.
9. **Scope as space-delimited string** – `RequireClaim("scope","api1")` fails if scope is `"api1 openid"`.
10. **Reference token sent to JWT handler** – opaque tokens need introspection.
11. **DPoP tokens** – sent with `Authorization: DPoP` scheme, not `Bearer`; a plain JWT handler won't read them. Conversely a DPoP-bound token sent as Bearer is rejected if DPoP validation is on.
12. **Header format** – must be `Authorization: Bearer <token>`; no quotes, no double "Bearer".
13. **Multiple APIs / IdentityServer versions** – Microsoft.IdentityModel package version mismatches (e.g., mixed 7.x/8.x of `System.IdentityModel.Tokens.Jwt` and `Microsoft.IdentityModel.*`) cause cryptic signature failures; align versions.
14. **HTTPS metadata** – `RequireHttpsMetadata = true` with http authority throws; only disable in dev.

Decode the token (jwt.ms) and compare `iss`, `aud`, `typ`, `exp`, `scope` against your config.
