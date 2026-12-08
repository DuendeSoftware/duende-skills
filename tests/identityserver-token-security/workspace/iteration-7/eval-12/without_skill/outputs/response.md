# private_key_jwt audience: moving from token endpoint URL to the issuer

Recent guidance (the OAuth JWT client authentication update, RFC 7523bis — published as the RFC you reference — and FAPI 2.0) says the client assertion's `aud` must be **exactly the authorization server's issuer identifier**, as a single string, and the assertion should carry `typ: client-authentication+jwt`. Sending the token endpoint URL (or arrays of audiences) enabled audience-confusion attacks, where an assertion meant for one server is replayed against another.

> Note: I can't confirm the exact RFC number from memory; the change below matches the published 7523bis/FAPI 2.0 guidance.

## Client changes
```csharp
var now = DateTime.UtcNow;
var descriptor = new SecurityTokenDescriptor
{
    Issuer = clientId,
    Audience = "https://identity.example.com",   // issuer, NOT .../connect/token
    IssuedAt = now,
    NotBefore = now,
    Expires = now.AddSeconds(60),
    TokenType = "client-authentication+jwt",
    Claims = new Dictionary<string, object>
    {
        ["sub"] = clientId,
        ["jti"] = Guid.NewGuid().ToString()
    },
    SigningCredentials = signingCredentials   // PS256/ES256
};
var assertion = new JsonWebTokenHandler().CreateToken(descriptor);
```
- `aud` = issuer string from discovery (`issuer` value), single value.
- `typ` header = `client-authentication+jwt`.
- Short `exp`, unique `jti`.
- If you use Duende.AccessTokenManagement / OIDC handler with a custom `IClientAssertionService`, update it there.

## IdentityServer v8 host
```csharp
builder.Services.AddIdentityServer(options =>
{
    // Enforce: aud must be the issuer, typ must be client-authentication+jwt
    options.Preview.StrictClientAssertionAudienceValidation = true;
})
    .AddJwtBearerClientAuthentication()
    ...
```

## What the server does before you flip the switch
In the default (non-strict) mode IdentityServer is lenient for compatibility: it accepts several audiences — the issuer, the token endpoint URL, and other endpoint URLs (PAR, introspection, revocation, etc.), including array `aud` values — and doesn't require the `typ` header. It does still validate signature, `iss`=`sub`=client_id, expiry, and `jti` replay. It also logs/warns when a client uses a legacy audience form, so you can watch the logs to find clients that still send the token endpoint URL.

## Rollout
1. Keep strict mode off; update every client to send `aud` = issuer and `typ` = `client-authentication+jwt`.
2. Monitor logs for legacy-audience assertions until none remain.
3. Turn on strict validation; legacy assertions now fail with `invalid_client`.
4. For FAPI 2.0, also require PAR, DPoP/mTLS, and PS256/ES256.
