# Client assertion `aud`, and SAML bearer assertions

## The `aud` value
Set `aud` to the **authorization server's issuer identifier**, and only that:

- Use exactly the `issuer` value from the discovery document (`/.well-known/openid-configuration`), for example `https://sts.example.com`. It isn't necessarily your Authority URL string, so copy it from discovery (`disco.Issuer`).
- Make it the **only** `aud` value. Don't use an array that also includes other values (RFC 10070).
- **Never** use the token endpoint URL (`.../connect/token`), the PAR endpoint or the introspection endpoint. Using the token endpoint URL was the root cause of **CVE-2025-27370 / CVE-2025-27371** (token endpoint confusion attacks).
- The same rule applies to assertions sent with PAR requests, token and refresh requests, and the OAuth2 introspection handler's `UpdateClientAssertion` event.
- Set the JWT header `typ` to `client-authentication+jwt`. This opts into strict audience validation (RFC 7523bis). On IdentityServer, enable `StrictClientAssertionAudienceValidation`.
- Use a unique `jti` and a short `exp`. `iss` and `sub` are both the `client_id`.

```csharp
var descriptor = new SecurityTokenDescriptor
{
    Issuer = clientId,
    Audience = disco.Issuer,                 // ✅ "https://sts.example.com"
    // ❌ NOT "https://sts.example.com/connect/token"
    Expires = DateTime.UtcNow.AddMinutes(1),
    SigningCredentials = signingCredentials,
    AdditionalHeaderClaims = new Dictionary<string, object>
    {
        [JwtClaimTypes.TokenType] = "client-authentication+jwt"
    },
    Claims = new Dictionary<string, object>
    {
        [JwtClaimTypes.Subject] = clientId,
        [JwtClaimTypes.JwtId] = Guid.NewGuid().ToString()
    }
};
var jwt = new JsonWebTokenHandler().CreateToken(descriptor);
return new ClientAssertion { Type = OidcConstants.ClientAssertionTypes.JwtBearer, Value = jwt };
```

## SAML bearer assertions for client authentication
**No, not in new applications.** Don't use `urn:ietf:params:oauth:client-assertion-type:saml2-bearer` (`OidcConstants.ClientAssertionTypes.SamlBearer`) to authenticate clients, in line with current guidance and RFC 10070. Use JWT client assertions (`private_key_jwt`) or mTLS instead.

This doesn't affect SAML SSO or the SAML bearer **authorization grant**. It only applies to client authentication.
