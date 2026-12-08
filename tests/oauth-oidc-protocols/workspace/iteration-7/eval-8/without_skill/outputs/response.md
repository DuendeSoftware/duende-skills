# PAR and DPoP

Code + PKCE protects the **authorization code**. PAR protects the **authorization request**, and DPoP protects the **tokens** after they are issued.

## PAR: Pushed Authorization Requests (RFC 9126)
**Problem:** In a normal flow, every authorize parameter (scope, redirect_uri, code_challenge, claims, authorization_details) travels through the browser in the URL. The user or malware can read it, change it or tamper with it, and nothing proves its integrity. Long requests can also exceed URL length limits.

**How it works:**
1. The client POSTs the parameters straight to the `pushed_authorization_request_endpoint` over the back channel, with client authentication:
   ```
   POST /connect/par
   Authorization: Basic ...
   response_type=code&client_id=web.app&redirect_uri=...&scope=openid api1&code_challenge=...&code_challenge_method=S256&state=...
   ```
2. The server responds with `{"request_uri":"urn:ietf:params:oauth:request_uri:abc","expires_in":60}`.
3. The browser is redirected with only `client_id` and `request_uri`: `/connect/authorize?client_id=web.app&request_uri=urn:...`.

**Benefits:** the parameters are confidential and can't be tampered with, the client is authenticated before the user interaction even begins, it's harder to inject a fake `redirect_uri`, URLs stay short, and the request can be used only once and expires quickly.

## DPoP: Demonstrating Proof of Possession (RFC 9449)
**Problem:** Bearer tokens work for whoever holds them. A token leaked through logs, a proxy, XSS or a compromised API can be replayed by anyone.

**How it works:**
1. The client creates a key pair.
2. On every token request and API call it sends a `DPoP` header. The header is a JWT signed with the private key and contains the public key (`jwk`), `htm` (HTTP method), `htu` (URL), `iat`, a unique `jti`, and for API calls `ath` (a hash of the access token). The server may also require a `nonce`.
3. The authorization server binds the token to the key's thumbprint through the `cnf.jkt` claim, and sets `token_type` to `DPoP`.
4. The API receives `Authorization: DPoP <token>` together with a fresh proof, and checks that the proof's key matches `cnf.jkt`, that the method and URL match, and that the proof hasn't been replayed.

**Benefits:** a stolen access or refresh token is useless without the private key. That makes refresh token reuse safer and especially helps public clients, which can't hold a client secret. It works at the application layer, unlike mTLS, which needs TLS client certificates.

## When you need them
- High-security or regulated settings such as open banking, healthcare and government, and FAPI 2.0, which requires PAR plus a sender-constrained mechanism (DPoP or mTLS).
- Rich or sensitive authorization requests (`authorization_details`, RAR).
- Public clients like SPAs and mobile apps, or any setup where tokens could leak (DPoP).
- For an ordinary confidential web app, code + PKCE is fine. PAR is cheap to add, and DPoP adds defense in depth.

## Duende / ASP.NET Core
IdentityServer client:
```csharp
new Client
{
    ClientId = "web.app",
    ClientSecrets = { new Secret("secret".Sha256()) },
    AllowedGrantTypes = GrantTypes.Code,
    RequirePushedAuthorization = true,  // PAR
    RequireDPoP = true,                 // DPoP
    RedirectUris = { "https://app.example.com/signin-oidc" },
    AllowedScopes = { "openid", "profile", "api1" }
}
```
Client: .NET 9+ OIDC handler supports PAR (`o.PushedAuthorizationBehavior = PushedAuthorizationBehavior.Require`). For DPoP, use `Duende.AccessTokenManagement.OpenIdConnect` and set `DPoPJsonWebKey`. API: `Duende.AspNetCore.Authentication.JwtBearer` with `.ConfigureDPoPTokensForScheme("Bearer")`.

**Summary:** PKCE protects the code. PAR protects the integrity and confidentiality of the request. DPoP binds tokens to a key so stolen tokens can't be replayed. They work well together.
