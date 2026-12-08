# JAR (JWT Secured Authorization Requests) for `secure_app` with an RSA key

## How JAR makes the authorization request tamperproof

Normally the authorize request is a plain query string (`client_id`, `redirect_uri`, `scope`, `state`, ...) that goes through the browser, so the user, a browser extension or malware can read or change it (for example, adding scopes or swapping the `redirect_uri`).

With JAR (RFC 9101), the client puts **all** of these parameters into a JWT, the *request object*, and **signs it with its private RSA key**. It sends that JWT as the `request` parameter (or by reference via `request_uri`/PAR). IdentityServer:

1. checks the JWT signature against the **public key registered on the client**
2. checks `iss`/`client_id` (must be the client), `aud` (must be IdentityServer's issuer), and `exp`/`nbf`
3. uses the parameters **from the signed JWT**, and rejects the request if the query parameters conflict with them

Changing any parameter breaks the signature, so the request is **tamperproof (integrity-protected)**, and it's **authenticated**: only the holder of the private key could have created it. That gives you client authentication in the front channel.

## Server-side client configuration

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;

new Client
{
    ClientId = "secure_app",
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    RedirectUris = { "https://secure.example.com/signin-oidc" },
    AllowedScopes = { "openid", "profile", "api1" },

    // Reject authorize requests that don't carry a signed request object
    RequireRequestObject = true,

    ClientSecrets =
    {
        // Public RSA key as a JWK (public parameters only: kty, n, e, kid)
        new Secret
        {
            Type = IdentityServerConstants.SecretTypes.JsonWebKey,
            Value = """
            {"kty":"RSA","kid":"secure_app_2026","use":"sig","alg":"PS256",
             "e":"AQAB","n":"0vx7agoebGcQSuu..."}
            """
        }
        // Or, using an X.509 certificate instead:
        // new Secret
        // {
        //     Type = IdentityServerConstants.SecretTypes.X509CertificateBase64,
        //     Value = Convert.ToBase64String(cert.Export(X509ContentType.Cert))
        // }
    }
}
```

Register the private_key_jwt validator so the same key can also authenticate the client at the token endpoint:

```csharp
builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    .AddJwtBearerClientAuthentication();
```

## How the signing key is registered

- The client creates an RSA key pair (2048 bits or more) and **keeps the private key**, ideally in a key vault or HSM.
- Only the **public** key is registered with IdentityServer, as a `ClientSecret` of type `JsonWebKey` (JWK JSON) or `X509CertificateBase64` (base64 DER certificate). It's called a "secret", but it isn't confidential.
- When a request object arrives, IdentityServer finds the client's secrets of these types and validates the signature with them. The `kid` helps it choose the right key, and you can register several keys for rotation.
- The same key can be used for `private_key_jwt` client authentication and for signing request objects.

Generating the key (client side):

```csharp
var rsa = RSA.Create(2048);
var key = new RsaSecurityKey(rsa) { KeyId = "secure_app_2026" };
var publicJwk = JsonWebKeyConverter.ConvertFromRSASecurityKey(new RsaSecurityKey(rsa.ExportParameters(false)) { KeyId = key.KeyId });
publicJwk.Alg = "PS256";
var publicJwkJson = JsonSerializer.Serialize(publicJwk); // register this on the server
```

## Client side: creating the request object

```csharp
var handler = new JsonWebTokenHandler();
var requestObject = handler.CreateToken(new SecurityTokenDescriptor
{
    Issuer = "secure_app",
    Audience = "https://identity.example.com",
    TokenType = "oauth-authz-req+jwt",
    Expires = DateTime.UtcNow.AddMinutes(1),
    SigningCredentials = new SigningCredentials(key, SecurityAlgorithms.RsaSsaPssSha256),
    Claims = new Dictionary<string, object>
    {
        ["client_id"] = "secure_app",
        ["response_type"] = "code",
        ["redirect_uri"] = "https://secure.example.com/signin-oidc",
        ["scope"] = "openid profile api1",
        ["state"] = state,
        ["nonce"] = nonce,
        ["code_challenge"] = codeChallenge,
        ["code_challenge_method"] = "S256"
    }
});
// GET /connect/authorize?client_id=secure_app&request=<requestObject>
```

With the ASP.NET Core OIDC handler, set the `request` parameter in `OnRedirectToIdentityProvider` (and clear the other parameters). Combining JAR with PAR is the strongest option.

Notes:
- JAR requires the Standard or Advanced edition (legacy Enterprise).
- In your code, read validated values from `ValidatedAuthorizeRequest.RequestObjectValues`, or from `AuthorizationRequest.RequestObjectValues` via `IIdentityServerInteractionService.GetAuthorizationContextAsync`.
- `request_uri` (by reference) is disabled by default because of SSRF risk. Prefer PAR.
