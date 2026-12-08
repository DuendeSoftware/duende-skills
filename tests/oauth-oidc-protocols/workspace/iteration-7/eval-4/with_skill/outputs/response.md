# Is implicit flow in a React SPA insecure? Yes.

Your colleague is right. The **implicit flow is deprecated**: the OAuth 2.0 Security BCP (RFC 9700) and OAuth 2.1 remove it. There are two separate problems.

## Problem 1: the implicit flow itself
- **Tokens in the URL fragment.** The access token comes back as `#access_token=...`. It ends up in browser history, can leak through Referer headers, logs and extensions, and is open to redirect manipulation.
- **No PKCE and no client authentication.** There's no binding between the party that started the request and the party that receives the token, so token injection and replay are possible.
- **No refresh tokens.** Apps fall back to hidden-iframe "silent renew", which modern browsers break by blocking third-party cookies (ITP, SameSite).
- **No sender-constraint.** Anyone holding the token can use it.

## Problem 2: tokens in the browser at all
Even with authorization code + PKCE done entirely in JavaScript, the tokens still live in browser memory or storage. **Any XSS** (or a compromised npm dependency) can read them, or use them while the user's page is open. `localStorage` and `sessionStorage` offer no protection. A public client running in the browser can't keep a secret.

## What to do instead: the BFF pattern (recommended)
Use a **Backend-for-Frontend**: a small ASP.NET Core host that serves or sits alongside your React app.
1. The BFF is a **confidential client**. It runs **authorization code + PKCE** server-side, with a client secret.
2. Tokens (access and refresh) stay **on the server**. The browser only gets an **HttpOnly, Secure, SameSite=strict session cookie**.
3. React calls `/api/...` on the BFF with the cookie. The BFF attaches the access token and proxies to your API, refreshing tokens automatically.
4. Anti-forgery protection comes from a required custom header (`X-CSRF: 1`) plus SameSite cookies.

With Duende.BFF:
```csharp
// Program.cs of the BFF host
using Duende.Bff.Yarp;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddBff()
    .AddRemoteApis();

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
    o.Authority = builder.Configuration["IdentityServer:Authority"];
    o.ClientId = "react.bff";
    o.ClientSecret = builder.Configuration["Bff:ClientSecret"];
    o.ResponseType = "code";            // auth code (+ PKCE, on by default)
    o.ResponseMode = "query";
    o.Scope.Clear();
    o.Scope.Add("openid"); o.Scope.Add("profile");
    o.Scope.Add("api1"); o.Scope.Add("offline_access");
    o.SaveTokens = true;
    o.GetClaimsFromUserInfoEndpoint = true;
    o.MapInboundClaims = false;
});

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseDefaultFiles();
app.UseStaticFiles();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.MapBffManagementEndpoints();            // /bff/login, /bff/logout, /bff/user

app.MapRemoteBffApiEndpoint("/api", new Uri("https://api.example.com"))
   .WithAccessToken(RequiredTokenType.User);

app.MapFallbackToFile("index.html");
app.Run();
```

Client registration in IdentityServer:
```csharp
new Client
{
    ClientId = "react.bff",
    ClientSecrets = { new Secret("secret".Sha256()) },
    AllowedGrantTypes = GrantTypes.Code,     // no more Implicit
    RequirePkce = true,
    RedirectUris = { "https://app.example.com/signin-oidc" },
    PostLogoutRedirectUris = { "https://app.example.com/signout-callback-oidc" },
    AllowedScopes = { "openid", "profile", "api1" },
    AllowOfflineAccess = true,
    RefreshTokenUsage = TokenUsage.OneTimeOnly
}
```

React side: there are no tokens, and no oidc-client library is needed.
```js
const res = await fetch('/api/orders', { headers: { 'X-CSRF': '1' } });
if (res.status === 401) window.location.href = '/bff/login?returnUrl=' + encodeURIComponent(location.pathname);
const user = await (await fetch('/bff/user', { headers: { 'X-CSRF': '1' } })).json();
// logout: navigate to the logoutUrl claim returned by /bff/user
```

## If you really can't add a backend
Your fallback is **authorization code + PKCE in the browser** (for example with `oidc-client-ts`). Stop using implicit, and add these protections:
- Keep tokens in memory only.
- Use short access token lifetimes.
- Use refresh token rotation (`OneTimeOnly`), with an absolute lifetime.
- Use a strict Content Security Policy.
- Use `AllowedCorsOrigins`, exact redirect URIs, and ideally DPoP to sender-constrain tokens.

This is still weaker than a BFF against XSS. The IETF "OAuth 2.0 for Browser-Based Apps" guidance recommends the BFF pattern as the most secure option.

## Summary
| Approach | Verdict |
|---|---|
| Implicit flow | ❌ Deprecated, don't use |
| Code + PKCE in the SPA | ⚠️ Acceptable, but tokens are exposed to XSS |
| **BFF (code + PKCE server-side, cookie to the SPA)** | ✅ Recommended |
