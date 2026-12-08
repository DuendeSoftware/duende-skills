# JAR (RFC 9101) for `secure_app`

## How JAR makes the request tamperproof
Instead of plain query parameters, the client packs all authorization parameters (client_id, redirect_uri, scope, state, nonce, code_challenge, ...) into a JWT — the request object — signed with its private key, and sends it as `request=<jwt>`. IdentityServer verifies the signature with the client's registered public key, and checks `iss` = client_id, `aud` = the IdentityServer issuer, and expiry. Anything changed in the browser breaks the signature, so redirect_uri, scopes, etc. can't be modified, and the request proves it came from the client. Parameters outside the JWT are ignored/must match.

## Server-side client configuration
```csharp
var rsaPublicJwk = """
{
  "kty":"RSA",
  "kid":"secure_app_key_1",
  "use":"sig",
  "alg":"RS256",
  "e":"AQAB",
  "n":"<base64url modulus>"
}
""";

new Client
{
    ClientId = "secure_app",
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    RedirectUris = { "https://secure.example.com/callback" },
    AllowedScopes = { "openid", "profile", "api1" },

    // Must always send signed request objects
    RequireRequestObject = true,

    ClientSecrets =
    {
        // Public key used to validate request objects (and private_key_jwt client auth)
        new Secret
        {
            Type = IdentityServerConstants.SecretTypes.JsonWebKey,
            Value = rsaPublicJwk
        }
    }
}
```

## How the key is registered
- The client generates an RSA key pair (≥2048 bits) and keeps the private key.
- Only the public key is registered as a client secret of type `JsonWebKey` (or `X509CertificateBase64` with a cert). IdentityServer uses it to verify request objects and `private_key_jwt` assertions.
- Rotate by adding a second key with a new `kid` before removing the old one.

## Host
JAR support is on by default for the authorize endpoint. To also allow `request_uri` (by reference), set `options.Endpoints.EnableJwtRequestUri = true` — leave it off unless needed (SSRF risk).

## Client side
```csharp
// Signing the request object with the client's private key
var handler = new JsonWebTokenHandler();
var jwt = handler.CreateToken(new SecurityTokenDescriptor
{
    Issuer = "secure_app",
    Audience = "https://identity.example.com",
    Expires = DateTime.UtcNow.AddMinutes(5),
    Claims = new Dictionary<string, object>
    {
        ["client_id"] = "secure_app",
        ["response_type"] = "code",
        ["redirect_uri"] = "https://secure.example.com/callback",
        ["scope"] = "openid profile api1",
        ["state"] = state,
        ["nonce"] = nonce,
        ["code_challenge"] = challenge,
        ["code_challenge_method"] = "S256"
    },
    SigningCredentials = new SigningCredentials(new RsaSecurityKey(rsa) { KeyId = "secure_app_key_1" }, SecurityAlgorithms.RsaSsaPssSha256),
    TokenType = "oauth-authz-req+jwt"
});
```
Combine with PAR for the strongest setup.
