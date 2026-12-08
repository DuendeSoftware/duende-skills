# Authorization Code Flow with PKCE, Step by Step

## The roles
- **User**: the resource owner / end-user.
- **Your web app**: the client / relying party.
- **IdentityServer**: the authorization server / OpenID Provider.
- **API**: the resource server.

OAuth 2.0 handles *authorization*: it gets you access tokens for APIs. OpenID Connect adds *authentication* on top: the **ID token** tells you who the user is.

## What is PKCE and why is it needed?
PKCE stands for Proof Key for Code Exchange (RFC 7636). The authorization code comes back through the browser, in the redirect URL. That means it can leak through logs, browser history, Referer headers, malicious extensions, or a hijacked custom URI scheme on mobile.

Without PKCE, anyone who steals the code could redeem it. PKCE binds the code to the client instance that started the login:
- The client makes a random secret, the `code_verifier`.
- It sends only the hash of that secret, the `code_challenge`, on the front channel.
- It reveals the verifier only on the back channel when it redeems the code.

A stolen code is useless without the verifier. PKCE also protects against authorization-code injection, so it's recommended even for confidential web apps that have a client secret. OAuth 2.1 makes it mandatory. Duende IdentityServer requires it by default (`RequirePkce = true`), and the ASP.NET Core OIDC handler sends it automatically (`UsePkce = true`).

## The flow

```
Client            Browser                 IdentityServer
  | 1 make verifier/challenge                 |
  | 2 302 ---------> GET /connect/authorize?...code_challenge
  |                 | 3 login + consent  <--> |
  | 4 <------------ 302 redirect_uri?code=..&state=..
  | 5 POST /connect/token code + code_verifier --------->|
  | 6 <------------- id_token, access_token, (refresh_token)
```

### Step 0: Discovery
The client fetches `https://identity.example.com/.well-known/openid-configuration` to learn the `authorization_endpoint`, `token_endpoint`, `jwks_uri` and other endpoints. Don't hardcode them.

### Step 1: Generate the PKCE pair (and state and nonce)
```
code_verifier  = random 43–128 chars (high entropy), e.g. dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk
code_challenge = BASE64URL(SHA256(code_verifier))  = E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM
state          = random value, CSRF protection, stored in a cookie
nonce          = random value, bound to the ID token to stop replay
```
The verifier is stored server-side or in a protected correlation cookie. It never goes to the browser in a URL.

### Step 2: Authorization request (front channel, browser redirect)
```
HTTP/1.1 302 Found
Location: https://identity.example.com/connect/authorize?
  response_type=code
  &client_id=web.app
  &redirect_uri=https%3A%2F%2Fapp.example.com%2Fsignin-oidc
  &scope=openid%20profile%20api1%20offline_access
  &state=af0ifjsldkj
  &nonce=n-0S6_WzA2Mj
  &code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM
  &code_challenge_method=S256
  &response_mode=form_post
```
Always use `S256`. `plain` provides almost no protection.

### Step 3: User authenticates and consents
IdentityServer checks the request:
- The client exists.
- The `redirect_uri` exactly matches a registered one.
- The scopes are allowed.
- PKCE is present.

Then it shows the login UI (and MFA if configured) and consent if required. Your app never sees the password.

### Step 4: Authorization response (front channel)
IdentityServer stores the `code_challenge` with a short-lived, single-use code (5 minutes by default) and returns:
```
POST https://app.example.com/signin-oidc     (form_post; or 302 ?code=... for query mode)
code=SplxlOBeZQQYbYS6WxSbIA&state=af0ifjsldkj
```
The client checks that `state` matches what it stored. If it doesn't, it rejects the response.

### Step 5: Token request (back channel, server to server)
```
POST /connect/token
Content-Type: application/x-www-form-urlencoded
Authorization: Basic base64(web.app:secret)

grant_type=authorization_code
&code=SplxlOBeZQQYbYS6WxSbIA
&redirect_uri=https%3A%2F%2Fapp.example.com%2Fsignin-oidc
&code_verifier=dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk
```
IdentityServer computes `BASE64URL(SHA256(code_verifier))` and compares it with the stored challenge. It also checks the client authentication, that the code hasn't been used before, and that the `redirect_uri` matches.

### Step 6: Token response
```json
{
  "id_token": "eyJ...",
  "access_token": "eyJ...",
  "refresh_token": "8xLOxBtZp8",
  "token_type": "Bearer",
  "expires_in": 3600,
  "scope": "openid profile api1 offline_access"
}
```
A refresh token is only issued when `offline_access` was requested and the client allows it.

### Step 7: The client validates the ID token
- Check the signature against the keys from `jwks_uri`.
- `iss` must equal the authority.
- `aud` must equal the client ID.
- `exp` and `iat` must be valid, allowing for clock skew.
- `nonce` must match the stored nonce.
- `at_hash` must match the access token, if present.

The client then creates its own session cookie from the ID token claims. It can call `userinfo` for more claims.

### Step 8: Call APIs
The client sends `Authorization: Bearer <access_token>` to the API. The client treats the access token as **opaque**. Only the API validates it. Never use the access token to identify the user, and never send the ID token to an API.

## In ASP.NET Core (all of the above is automatic)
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
    o.ResponseType = "code";        // authorization code flow
    o.UsePkce = true;               // default already true
    o.Scope.Clear();
    o.Scope.Add("openid"); o.Scope.Add("profile");
    o.Scope.Add("api1"); o.Scope.Add("offline_access");
    o.SaveTokens = true;
    o.GetClaimsFromUserInfoEndpoint = true;
    o.MapInboundClaims = false;
});
builder.Services.AddAuthorization();

var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();
app.MapGet("/", () => "Hello World!").RequireAuthorization();
app.Run();
```

Matching client registration in IdentityServer:
```csharp
new Client
{
    ClientId = "web.app",
    ClientSecrets = { new Secret("secret".Sha256()) },
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    RedirectUris = { "https://app.example.com/signin-oidc" },
    PostLogoutRedirectUris = { "https://app.example.com/signout-callback-oidc" },
    AllowedScopes = { "openid", "profile", "api1" },
    AllowOfflineAccess = true
}
```

## Why not implicit or hybrid?
Implicit flow returned tokens in the URL fragment, with no client authentication and no PKCE. It's deprecated. Authorization code + PKCE replaces it for every interactive client: web apps, native apps, and SPAs via the BFF pattern. For extra hardening, you can add PAR (pushed authorization requests) and DPoP (sender-constrained tokens).
