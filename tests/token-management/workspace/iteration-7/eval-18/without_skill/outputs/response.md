# Client assertion audience & SAML

**`aud` for private_key_jwt:** Use the authorization server's **issuer identifier** (e.g. `https://sts.example.com`) as the single `aud` value — a string, not an array. Historically RFC 7523/OIDC allowed the token endpoint URL (and many clients sent several values), but a 2025 disclosure (affecting many OAuth/OIDC implementations incl. a Duende advisory) showed that ambiguous audiences let a malicious AS reuse an assertion against another AS. The updated guidance (RFC 7523bis / OpenID Connect errata) requires `aud` = issuer only, and recommends the `typ` header `client-authentication+jwt`. Also: short `exp` (≈1 min), unique `jti`, `iss` = `sub` = client_id.

```csharp
var descriptor = new SecurityTokenDescriptor
{
    Issuer = clientId,
    Audience = "https://sts.example.com",   // issuer, not token endpoint
    Expires = DateTime.UtcNow.AddMinutes(1),
    TokenType = "client-authentication+jwt",
    Claims = new Dictionary<string, object> { ["sub"] = clientId, ["jti"] = Guid.NewGuid().ToString() },
    SigningCredentials = signingCredentials
};
```

**SAML bearer assertions for client auth:** RFC 7522 defines `urn:ietf:params:oauth:client-assertion-type:saml2-bearer`, so in theory yes. In practice Duende IdentityServer (and Duende.AccessTokenManagement's `IClientAssertionService`) is built around JWT assertions; IdentityServer doesn't validate SAML client assertions out of the box. You'd need a custom `ISecretParser`/`ISecretValidator` in IdentityServer. Recommendation: use JWT (private_key_jwt) or mTLS instead.
