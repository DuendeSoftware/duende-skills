## Pattern 10: Client Assertions (private_key_jwt)

Use `IClientAssertionService` to authenticate with signed JWTs instead of shared client secrets. This is recommended for production deployments. This pattern extends the core `token-management` skill.

```csharp
public class JwtClientAssertionService : IClientAssertionService
{
    private readonly SigningCredentials _signingCredentials;

    public JwtClientAssertionService(SigningCredentials signingCredentials)
    {
        _signingCredentials = signingCredentials;
    }

    public Task<ClientAssertion?> GetClientAssertionAsync(
        string? clientName = null,
        TokenRequestParameters? parameters = null)
    {
        var now = DateTime.UtcNow;

        var token = new SecurityTokenDescriptor
        {
            Issuer = "my_client_id",
            // ✅ CRITICAL: Audience must be the authorization server's issuer URL,
            // NOT the token endpoint URL — see CVE-2025-27370 / CVE-2025-27371
            Audience = "https://identity.example.com",
            Expires = now.AddMinutes(5),
            IssuedAt = now,
            NotBefore = now,
            SigningCredentials = _signingCredentials,
            // ✅ Marks this JWT as a client-authentication assertion, opting into
            //    strict audience validation on the server (RFC 7523bis)
            AdditionalHeaderClaims = new Dictionary<string, object>
            {
                [JwtClaimTypes.TokenType] = "client-authentication+jwt" // sets the JWT "typ" header
            },
            Claims = new Dictionary<string, object>
            {
                ["sub"] = "my_client_id",
                ["jti"] = Guid.NewGuid().ToString()
            }
        };

        var handler = new JsonWebTokenHandler();
        var jwt = handler.CreateToken(token);

        return Task.FromResult<ClientAssertion?>(new ClientAssertion
        {
            Type = OidcConstants.ClientAssertionTypes.JwtBearer,
            Value = jwt
        });
    }
}

// Registration
builder.Services.AddSingleton<IClientAssertionService, JwtClientAssertionService>();
```

### CRITICAL: Audience for Client Assertions

```csharp
// ❌ WRONG: Audience set to the token endpoint URL
// Root cause of CVE-2025-27370 and CVE-2025-27371
Audience = "https://identity.example.com/connect/token"

// ✅ CORRECT: Audience must be the authorization server's issuer URL
Audience = "https://identity.example.com"
```

> **CVE-2025-27370 / CVE-2025-27371** — These vulnerabilities were caused by setting the client assertion JWT audience to the token endpoint URL rather than the issuer URL. Authorization servers that accept both values are susceptible to token endpoint confusion attacks. Always set `Audience` to the issuer URL obtained from the OIDC discovery document (`issuer` claim / `disco.Issuer`).

### Typed Client-Authentication Assertions (`typ` header)

Set the JWT `typ` header to `client-authentication+jwt` on the assertion:

```csharp
// With JwtSecurityToken / JsonWebToken:
token.Header[JwtClaimTypes.TokenType] = "client-authentication+jwt";

// With SecurityTokenDescriptor (as above):
AdditionalHeaderClaims = new Dictionary<string, object>
{
    [JwtClaimTypes.TokenType] = "client-authentication+jwt"
}
```

This explicitly marks the JWT as a client-authentication assertion and opts into **strict audience validation** on the server (RFC 7523bis). Enable the matching server-side check with the IdentityServer option `StrictClientAssertionAudienceValidation`. Combined with `Audience = <issuer>`, it closes token-endpoint confusion attacks.

### RFC 10070 and SAML Bearer Assertions

The current docs align with [RFC 10070](https://www.rfc-editor.org/rfc/rfc10070.html): the authorization server's issuer identifier (exactly the `issuer` value from the discovery document, which is not necessarily the Authority URL) must be the **only** `aud` value, and the same applies to PAR requests and token requests (a `ClientAssertionFactory` is called for both). Don't use the token or PAR endpoint URL. Don't use SAML bearer assertions (`urn:ietf:params:oauth:client-assertion-type:saml2-bearer`, `OidcConstants.ClientAssertionTypes.SamlBearer`) for client authentication in new applications; this does not affect SAML SSO or the SAML bearer authorization grant. The same audience rule applies to the `UpdateClientAssertion` event of the OAuth2 introspection handler (don't use the introspection endpoint URL).

### Pitfall: Incorrect Audience Value

```csharp
// ❌ Audience set to the token endpoint — security vulnerability
// Root cause of CVE-2025-27370 and CVE-2025-27371
Audience = "https://identity.example.com/connect/token"

// ✅ Audience must be the authorization server's issuer URL
Audience = "https://identity.example.com"
```

> CVE-2025-27370 and CVE-2025-27371 were caused by this exact mistake. Authorization servers that accept both values allow token endpoint confusion attacks.

### Client Assertions With OpenID Connect

With `AddOpenIdConnectAccessTokenManagement`, the same `IClientAssertionService` authenticates refresh/revoke requests (client name derived from the OIDC scheme name). The library also hooks the OIDC handler events and automatically adds the client assertion to the **authorization code exchange** and, on .NET 9+, the **pushed authorization request** (`OnPushAuthorization`). `ClientAssertionFactory` (`Func<Task<ClientAssertion>>`) creates a fresh assertion (unique `jti`) per attempt, so retries (PAR, token requests) don't reuse one.

Signed authorization requests (JAR, RFC 9101) are **not** created by the library; sign the `request` object in your own event handler (see `dpop.md`, "Combining DPoP with custom OpenID Connect events").

> ⚠️ The library relies on its own OIDC event handlers: always **wrap** existing handlers instead of replacing them, and never set `OpenIdConnectOptions.EventsType` (it replaces all handlers at runtime).

### Related Resources

- [Advanced: Client Assertions](https://docs.duendesoftware.com/accesstokenmanagement/advanced/client-assertions/)
