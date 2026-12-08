# Moving private_key_jwt clients to RFC 10070 strict audience (FAPI 2.0)

## Why

RFC 10070 (the successor of the RFC 7523bis draft) closes an **audience-confusion** attack. A client that trusts several authorization servers can be tricked by a malicious one into creating an assertion that is valid at another server, for example when the audience is an endpoint URL the attacker controls or advertises. The fix is to bind each assertion to **exactly one authorization server, using its issuer identifier**.

## 1. Client changes (do these first)

For every `client_assertion` (token endpoint **and** PAR endpoint, plus introspection, revocation, CIBA if used):

- `aud` = **the issuer identifier** from discovery (`issuer`), e.g. `"https://identity.example.com"`. Use it **as a single string**, not the token endpoint URL and not an array. FAPI 2.0 requires a string.
- JWT header `typ` = **`client-authentication+jwt`**.
- Keep `iss` = `sub` = client_id, a unique `jti`, short `exp`, PS256/ES256 signatures.

```csharp
var disco = await http.GetDiscoveryDocumentAsync(authority);

var handler = new JsonWebTokenHandler();
var assertion = handler.CreateToken(new SecurityTokenDescriptor
{
    Issuer = clientId,
    Audience = disco.Issuer,                          // NOT disco.TokenEndpoint
    TokenType = "client-authentication+jwt",          // typ header
    Claims = new Dictionary<string, object>
    {
        [JwtClaimTypes.Subject] = clientId,
        [JwtClaimTypes.JwtId] = Guid.NewGuid().ToString(),
    },
    IssuedAt = DateTime.UtcNow,
    Expires = DateTime.UtcNow.AddSeconds(60),
    SigningCredentials = new SigningCredentials(clientKey, SecurityAlgorithms.RsaSsaPssSha256)
});
```

If you use `Duende.AccessTokenManagement` or a custom `IClientAssertionService`, update it the same way. Make sure the library doesn't serialize `aud` as an array.

## 2. IdentityServer v8 host

```csharp
builder.Services.AddIdentityServer(opt =>
    {
        opt.StrictClientAssertionAudienceValidation = true;   // default false (v8 top-level option)
        // v7 equivalent: opt.Preview.StrictClientAssertionAudienceValidation = true;

        // FAPI 2.0 companions
        opt.JwtValidationClockSkew = TimeSpan.FromSeconds(10);
        opt.SupportedClientAssertionSigningAlgorithms =
        [
            SecurityAlgorithms.RsaSsaPssSha256, SecurityAlgorithms.RsaSsaPssSha384, SecurityAlgorithms.RsaSsaPssSha512,
            SecurityAlgorithms.EcdsaSha256, SecurityAlgorithms.EcdsaSha384, SecurityAlgorithms.EcdsaSha512
        ];
    })
    .AddJwtBearerClientAuthentication();
```

With the option **on**:
- `aud` must be the issuer, as a string **or a single-element array**. Multi-element arrays and endpoint URLs are rejected.
- The `typ` header **must** be `client-authentication+jwt`. RFC 10070 only *recommends* it; IdentityServer's strict mode *requires* it.
- A trailing-slash difference in the issuer is tolerated, but don't depend on it.
- Strict mode applies only to **client authentication** assertions. `jwt-bearer` *authorization grants* can still use the issuer or token endpoint as audience.

## 3. What the server does before you turn it on (option off, the default)

- It accepts the **legacy audiences**: the issuer, issuer + `/connect/token` (the token endpoint URL), and also the PAR and CIBA endpoint URLs. `aud` **arrays** are accepted too. So your current clients keep working.
- **However**, any assertion that already has the header `typ: client-authentication+jwt` gets **strict validation for that token**, even with the option off. That lets you migrate clients one at a time. Once a client sends the `typ`, it's held to the RFC 10070 rules immediately, so send the issuer audience and the `typ` header together.

## Rollout plan

1. Update each client to `aud = issuer` (string) and `typ: client-authentication+jwt`. Verify it in staging. Because of the `typ` header, these clients are already validated strictly.
2. Check the logs for assertions still using endpoint-URL or array audiences or no `typ` (failures, or a custom secret-validator event if you added one).
3. When every client has migrated, set `StrictClientAssertionAudienceValidation = true`.
4. For FAPI 2.0: also check that clients send a **string** `aud` (IdentityServer would accept a single-element array, FAPI doesn't), and combine with PAR, PKCE, DPoP or mTLS, a 10 s clock skew and PS/ES algorithms. Configuration alone doesn't make you compliant: run the conformance suite.
