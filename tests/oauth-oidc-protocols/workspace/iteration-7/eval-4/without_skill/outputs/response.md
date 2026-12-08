# Is implicit flow in a SPA insecure? Yes, your colleague is right.

## Why implicit flow is deprecated
- **Tokens in the URL fragment.** The access token comes back in `#access_token=...`. URLs can leak through browser history, referrer headers, logs and extensions.
- **No sender binding and no PKCE.** An intercepted token can be used right away, and token injection can't be detected.
- **No refresh tokens.** Apps fall back to silent iframe renewal, which third-party cookie blocking (Safari ITP, Chrome) breaks.
- **Tokens live in JavaScript.** Any XSS can steal tokens from memory, localStorage or sessionStorage and send them elsewhere.
- The OAuth 2.0 Security BCP (RFC 9700) and OAuth 2.1 remove implicit flow.

## What to do instead
### Best option: Backend-for-Frontend (BFF)
Run a small server-side host, such as ASP.NET Core with Duende.BFF, that acts as a confidential client:
- It runs authorization code + PKCE with a client secret on the server.
- Tokens stay on the server. The browser only gets an `HttpOnly; Secure; SameSite=Strict` session cookie.
- The React app calls `/api/...` on the same origin, and the BFF forwards the call to the API with the access token attached.
- An anti-forgery header (`X-CSRF: 1`) protects against CSRF.
- The BFF handles refresh token management on the server.

```csharp
builder.Services.AddBff();
builder.Services.AddAuthentication(o =>
{
    o.DefaultScheme = "cookie";
    o.DefaultChallengeScheme = "oidc";
    o.DefaultSignOutScheme = "oidc";
})
.AddCookie("cookie", o =>
{
    o.Cookie.Name = "__Host-bff";
    o.Cookie.SameSite = SameSiteMode.Strict;
})
.AddOpenIdConnect("oidc", o =>
{
    o.Authority = "https://identity.example.com";
    o.ClientId = "spa-bff";
    o.ClientSecret = "secret";
    o.ResponseType = "code";
    o.UsePkce = true;
    o.SaveTokens = true;
    o.Scope.Add("api1");
    o.Scope.Add("offline_access");
    o.MapInboundClaims = false;
});
builder.Services.AddAuthorization();

var app = builder.Build();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();
app.MapBffManagementEndpoints();  // /bff/login, /bff/logout, /bff/user
app.MapRemoteBffApiEndpoint("/api", new Uri("https://api.example.com"))
   .WithAccessToken(RequiredTokenType.User);
app.Run();
```
React side: `fetch('/api/orders', { headers: { 'X-CSRF': '1' }, credentials: 'include' })`. Send the user to `/bff/login` to sign in.

### If you can't add a backend
Use authorization code + PKCE as a public client, for example with oidc-client-ts. Use short-lived access tokens, rotating refresh tokens and a strict CSP, and keep tokens in memory rather than localStorage. If you can, add DPoP to sender-constrain the tokens. This is much better than implicit flow, but XSS can still steal tokens, so a BFF is the recommended option.

On IdentityServer, remove `GrantTypes.Implicit` and set `AllowAccessTokensViaBrowser = false`.
