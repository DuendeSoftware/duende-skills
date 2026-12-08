# PAR and DPoP: What They Are and When You Need Them

Authorization code + PKCE protects the **authorization code** from interception. It leaves two gaps:
1. The **authorization request** travels through the browser as plain query parameters. These can be read, tampered with or made too long, and they aren't authenticated.
2. The resulting **access and refresh tokens are bearer tokens**. Whoever holds one can use it.

PAR closes the first gap, and DPoP closes the second.

## Pushed Authorization Requests (PAR, RFC 9126)
### What it is
Instead of putting `client_id`, `redirect_uri`, `scope`, `code_challenge` and so on in the browser URL, the client **POSTs them over the back channel** to the PAR endpoint, authenticating as itself. It gets back a short-lived `request_uri`, and only that reference goes through the browser.

```
1. POST /connect/par                 (client authenticated, e.g. Basic or private_key_jwt)
   response_type=code&client_id=web.app&redirect_uri=...&scope=openid api1
   &code_challenge=...&code_challenge_method=S256&state=...&nonce=...
   → 201 { "request_uri": "urn:ietf:params:oauth:request_uri:abc123", "expires_in": 60 }

2. 302 → /connect/authorize?client_id=web.app&request_uri=urn:ietf:params:oauth:request_uri:abc123

3. Rest is the normal code + PKCE flow (code → token endpoint with code_verifier)
```

### Security benefits compared with plain code + PKCE
- **Integrity.** An attacker or the user can't tamper with the parameters (scope, redirect_uri, and so on) in the browser.
- **Confidentiality.** The parameters, which may include PII or rich authorization details, don't appear in URLs, history or logs.
- **Early client authentication.** The server authenticates the client and rejects bad requests *before* the user interacts.
- **No URL length limits**, which matters for large requests such as `authorization_details`.
- **Single use and short lifetime** for the `request_uri`.

### In Duende IdentityServer (v7+, Business edition)
```csharp
// server: optionally require PAR
builder.Services.AddIdentityServer(o => o.PushedAuthorization.Required = true);
new Client { ClientId = "web.app", RequirePushedAuthorization = true, /* ... */ };

// ASP.NET Core client (.NET 9+): PAR is used automatically when advertised
.AddOpenIdConnect("oidc", o =>
{
    o.Authority = "https://identity.example.com";
    o.PushedAuthorizationBehavior = PushedAuthorizationBehavior.Require;
});
```

## DPoP: Demonstrating Proof-of-Possession (RFC 9449)
### What it is
DPoP turns bearer tokens into **sender-constrained** tokens.
1. The client generates a key pair (for example ES256) and keeps the private key.
2. With each token request, it sends a **DPoP proof**: a JWT in the `DPoP` header, signed with the private key. The proof contains the public JWK and the claims `htm` (HTTP method), `htu` (URL), `iat`, `jti`, and an optional server `nonce`.
3. IdentityServer binds the issued access token, and the refresh token for public clients, to that key: `"cnf": { "jkt": "<SHA-256 thumbprint>" }`. The `token_type` is `DPoP`.
4. On each API call, the client sends `Authorization: DPoP <token>` plus a **fresh proof** for that request, which also includes `ath`, the hash of the access token.
5. The API checks that the proof's signature, `htm`, `htu` and `ath` are valid, that it's fresh (`jti` and `iat`), and that its key thumbprint matches `cnf.jkt`.

```
POST /connect/token
DPoP: eyJ0eXAiOiJkcG9wK2p3dCIsImFsZyI6IkVTMjU2IiwiandrIjp7Li4ufX0...
grant_type=authorization_code&code=...&code_verifier=...

GET /orders
Authorization: DPoP eyJhbGciOi...
DPoP: <new proof with htm=GET, htu=https://api.example.com/orders, ath=...>
```

### Security benefits
- **A stolen token is useless** without the private key. This covers leaks from logs, proxies, a compromised API that replays tokens elsewhere, and XSS exfiltration when the key is non-extractable.
- **Refresh tokens for public clients are bound** to the key too, which is important for SPAs and native apps.
- It works at the application layer, so it's easier to deploy than mTLS certificate-bound tokens.

PKCE doesn't do any of this. It only proves that the party redeeming the **code** is the party that started the flow. After that, the tokens are plain bearer tokens.

### In Duende
```csharp
// IdentityServer client
new Client { ClientId = "web.app", RequireDPoP = true, /* ... */ };

// Client: Duende.AccessTokenManagement creates proofs automatically
builder.Services.AddOpenIdConnectAccessTokenManagement(o =>
    o.DPoPJsonWebKey = DPoPProofKey.ParseOrDefault(jwkJson));

// API: Duende.AspNetCore.Authentication.JwtBearer
builder.Services.AddAuthentication().AddJwtBearer(o => { o.Authority = "https://identity.example.com"; o.Audience = "api1"; });
builder.Services.ConfigureDPoPTokensForScheme(JwtBearerDefaults.AuthenticationScheme,
    o => o.TokenMode = DPoPMode.DPoPOnly);
```

## When do you need them?
| Scenario | PAR | DPoP |
|---|---|---|
| Typical internal web app (confidential client, BFF) | Optional (nice to have) | Optional |
| Highly sensitive data (finance, health, government), **FAPI 2.0** | **Required** | **Required** (or mTLS) |
| Large or rich authorization requests (`authorization_details`), PII in requests | ✅ | — |
| Public clients (SPA without BFF, native, mobile) holding tokens | Helpful | ✅ Strongly recommended |
| Tokens crossing many hops or partners where leakage is a risk | — | ✅ |

## Summary
- **Code + PKCE:** protects the code exchange. It's still the baseline for every interactive flow.
- **+ PAR:** protects the **front-channel request**, making it authenticated, tamper-proof and confidential.
- **+ DPoP:** protects the **tokens**, which become bound to the client's key so a stolen one can't be replayed.

Together they make up the core of the FAPI 2.0 Security Profile, which Duende IdentityServer supports from v7.3+.
