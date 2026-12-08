# Authorization Code Flow with PKCE, step by step

## What PKCE is and why it's needed
PKCE (Proof Key for Code Exchange, RFC 7636) ties the authorization code to the client that started the login. The client creates a random secret, the `code_verifier`, and sends only its hash, the `code_challenge`, in the front-channel request. When it later redeems the code, it must send the original verifier. If an attacker intercepts the code (through a malicious app, logs, referrer headers, browser history or an open redirect), they can't redeem it without the verifier. PKCE also blocks authorization code injection attacks. OAuth 2.1 and the OAuth Security BCP require PKCE for all clients, including confidential server-side web apps.

## The flow

**1. Client prepares**
- `code_verifier` = 43–128 chars of high-entropy random data (base64url)
- `code_challenge` = BASE64URL(SHA256(code_verifier)), with `code_challenge_method=S256` (never `plain`)
- `state` (CSRF protection) and `nonce` (ID token replay protection) are random values stored in the user's session or a correlation cookie

**2. Redirect to the authorize endpoint (front channel)**
```
GET https://identity.example.com/connect/authorize?
  response_type=code
  &client_id=web.app
  &redirect_uri=https://app.example.com/signin-oidc
  &scope=openid profile api1 offline_access
  &state=af0ifjsldkj
  &nonce=n-0S6_WzA2Mj
  &code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM
  &code_challenge_method=S256
  &response_mode=form_post
```

**3. User authenticates and consents** at the identity provider, which stores the challenge with the code it issues.

**4. Callback with the code**
```
POST https://app.example.com/signin-oidc
code=SplxlOBeZQQYbYS6WxSbIA&state=af0ifjsldkj
```
The client checks that `state` matches what it stored.

**5. Code exchange (back channel)**
```
POST /connect/token
Content-Type: application/x-www-form-urlencoded
Authorization: Basic base64(web.app:secret)

grant_type=authorization_code
&code=SplxlOBeZQQYbYS6WxSbIA
&redirect_uri=https://app.example.com/signin-oidc
&code_verifier=dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk
```
The server hashes the verifier and compares it with the stored challenge. It also checks the client authentication and that the `redirect_uri` matches. The code can be used only once and expires quickly.

**6. Token response**
```json
{ "id_token": "...", "access_token": "...", "refresh_token": "...",
  "token_type": "Bearer", "expires_in": 3600 }
```

**7. Client validates the ID token**: signature (keys from the JWKS), `iss`, `aud`, `exp`, and that `nonce` matches. It then creates the local session, usually a cookie.

**8. Calling APIs**: send `Authorization: Bearer <access_token>`. When the token expires, use the refresh token to get a new one.

## ASP.NET Core setup (PKCE is on by default)
```csharp
builder.Services.AddAuthentication(o =>
{
    o.DefaultScheme = "cookie";
    o.DefaultChallengeScheme = "oidc";
})
.AddCookie("cookie")
.AddOpenIdConnect("oidc", o =>
{
    o.Authority = builder.Configuration["IdentityServer:Authority"];
    o.ClientId = "web.app";
    o.ClientSecret = "secret";
    o.ResponseType = "code";
    o.UsePkce = true;               // default
    o.ResponseMode = "form_post";
    o.Scope.Add("api1");
    o.Scope.Add("offline_access");
    o.SaveTokens = true;
    o.GetClaimsFromUserInfoEndpoint = true;
    o.MapInboundClaims = false;
});
// ...
app.UseAuthentication();
app.UseAuthorization();
```
On the IdentityServer side, set `AllowedGrantTypes = GrantTypes.Code` and `RequirePkce = true`, which is the default.
