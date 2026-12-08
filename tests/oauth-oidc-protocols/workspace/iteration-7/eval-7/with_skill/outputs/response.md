# Refresh Token Rotation with Duende IdentityServer

## How rotation works
A refresh token is a long-lived credential. With **rotation** (`RefreshTokenUsage = TokenUsage.OneTimeOnly`), every use of a refresh token returns a **new** refresh token, and the old one is consumed.

```
POST /connect/token
grant_type=refresh_token&refresh_token=RT1&client_id=web.app&client_secret=...

→ { "access_token": "AT2", "refresh_token": "RT2", "expires_in": 3600 }
```
- RT1 is now marked consumed. The client must store RT2 and use it next time.
- **Theft detection.** If an attacker steals RT1 and either party uses it after it has been rotated, the reuse is detectable. Duende IdentityServer can treat this as compromise and revoke the token family (see the `IRefreshTokenService` customization, `AcceptConsumedTokenAsync`). By default, the server rejects the consumed token with `invalid_grant`.
- **Lifetimes.** `SlidingRefreshTokenLifetime` extends the lifetime with each use, up to `AbsoluteRefreshTokenLifetime`. After that, the user must log in again.
- **Default:** in IdentityServer v7+, the default `RefreshTokenUsage` is **`ReUse`**, so you must set `OneTimeOnly` explicitly.
- **Trade-off:** concurrent refreshes, such as two requests racing, can fail with one-time tokens. Serialize refreshes in the client (Duende.AccessTokenManagement does this). IdentityServer v7 also lets consumed tokens be deleted or kept via `DeleteOneTimeOnlyRefreshTokensOnUse`. Keeping them with a short grace window helps with network retries.

You need the **`offline_access`** scope to get a refresh token at all. The client must have `AllowOfflineAccess = true`.

## IdentityServer configuration (Program.cs)
```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
    {
        // keep consumed one-time tokens briefly to allow detection/grace instead of deleting immediately
        options.PersistentGrants.DeleteOneTimeOnlyRefreshTokensOnUse = false;
    })
    .AddInMemoryIdentityResources(new IdentityResource[]
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    })
    .AddInMemoryApiScopes(new[] { new ApiScope("api1") })
    .AddInMemoryClients(new[]
    {
        new Client
        {
            ClientId = "web.app",
            ClientName = "Web Application",
            ClientSecrets = { new Secret("secret".Sha256()) },

            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,

            RedirectUris = { "https://app.example.com/signin-oidc" },
            PostLogoutRedirectUris = { "https://app.example.com/signout-callback-oidc" },

            AllowedScopes =
            {
                IdentityServerConstants.StandardScopes.OpenId,
                IdentityServerConstants.StandardScopes.Profile,
                IdentityServerConstants.StandardScopes.OfflineAccess, // "offline_access"
                "api1"
            },

            // Refresh tokens
            AllowOfflineAccess = true,                       // allow offline_access -> refresh tokens
            RefreshTokenUsage = TokenUsage.OneTimeOnly,      // rotation
            RefreshTokenExpiration = TokenExpiration.Sliding,
            SlidingRefreshTokenLifetime = 1296000,           // 15 days
            AbsoluteRefreshTokenLifetime = 2592000,          // 30 days hard cap
            UpdateAccessTokenClaimsOnRefresh = true,

            AccessTokenLifetime = 3600                       // short-lived access tokens
        }
    });

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseIdentityServer();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!");

app.Run();
```
In production, add a signing key and an operational store (EF `AddOperationalStore`). Refresh tokens are persisted grants, and they must survive restarts and be shared across instances.

## Client side (web app)
Request `offline_access`, save the tokens server-side, and let Duende.AccessTokenManagement refresh and rotate them automatically:
```csharp
builder.Services.AddAuthentication(o =>
{
    o.DefaultScheme = "cookie";
    o.DefaultChallengeScheme = "oidc";
})
.AddCookie("cookie")
.AddOpenIdConnect("oidc", o =>
{
    o.Authority = "https://identity.example.com";
    o.ClientId = "web.app";
    o.ClientSecret = "secret";
    o.ResponseType = "code";
    o.Scope.Clear();
    o.Scope.Add("openid");
    o.Scope.Add("profile");
    o.Scope.Add("api1");
    o.Scope.Add("offline_access");
    o.SaveTokens = true;
});

builder.Services.AddOpenIdConnectAccessTokenManagement();   // refreshes + stores the new rotated RT
builder.Services.AddUserAccessTokenHttpClient("api",
    configureClient: c => c.BaseAddress = new Uri("https://api.example.com/"));
```

Manual refresh with IdentityModel, if you're not using the library:
```csharp
var disco = await http.GetDiscoveryDocumentAsync("https://identity.example.com");
var r = await http.RequestRefreshTokenAsync(new RefreshTokenRequest
{
    Address = disco.TokenEndpoint,
    ClientId = "web.app",
    ClientSecret = "secret",
    RefreshToken = currentRefreshToken
});
if (r.IsError) { /* invalid_grant -> force re-login */ }
// ALWAYS persist r.RefreshToken; the old one is now dead
```

## Best practices
- Store refresh tokens server-side only: in the auth cookie session or a server-side session store, never in the browser.
- Revoke the refresh token at logout (`/connect/revocation` with `token_type_hint=refresh_token`).
- Combine rotation with an absolute lifetime. Consider DPoP to sender-constrain tokens for public clients.
