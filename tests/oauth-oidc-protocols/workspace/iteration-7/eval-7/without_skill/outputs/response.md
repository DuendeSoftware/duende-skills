# Refresh token rotation

## How it works
- The client asks for the `offline_access` scope and gets a refresh token along with the access token.
- When the access token expires, the client sends `grant_type=refresh_token&refresh_token=RT1`.
- With **rotation** (`OneTimeOnly`), the server returns a **new** refresh token RT2 and invalidates RT1. Every refresh token can be used only once.
- **Why:** a stolen refresh token becomes useless after one legitimate use. If an old token is presented again, that is a sign of theft, and the server can revoke the whole token family. Duende marks the old token as consumed, and you can customize the response, for example revoking everything.
- **The catch:** the client must store the new refresh token every time. Concurrent refreshes from parallel requests can race each other. Synchronize them, as `Duende.AccessTokenManagement` does, or allow a short grace window.
- With `ReUse`, the same refresh token stays valid. That is simpler but less secure. Sender-constrained tokens (DPoP or mTLS) make `ReUse` acceptable.

## IdentityServer client configuration
```csharp
new Client
{
    ClientId = "web.app",
    ClientName = "Web Application",
    ClientSecrets = { new Secret("secret".Sha256()) },

    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    RedirectUris = { "https://app.example.com/signin-oidc" },
    PostLogoutRedirectUris = { "https://app.example.com/signout-callback-oidc" },

    AllowOfflineAccess = true,   // enables offline_access / refresh tokens
    AllowedScopes = { "openid", "profile", "api1", "offline_access" },

    RefreshTokenUsage = TokenUsage.OneTimeOnly,          // rotation
    RefreshTokenExpiration = TokenExpiration.Sliding,
    SlidingRefreshTokenLifetime = 1296000,               // 15 days
    AbsoluteRefreshTokenLifetime = 2592000,              // 30 days hard cap
    UpdateAccessTokenClaimsOnRefresh = true,

    AccessTokenLifetime = 300                            // short-lived ATs
}
```

Program.cs (IdentityServer):
```csharp
builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(new IdentityResource[] { new IdentityResources.OpenId(), new IdentityResources.Profile() })
    .AddInMemoryApiScopes(new[] { new ApiScope("api1") })
    .AddInMemoryClients(Config.Clients);
// Use a persistent operational store (EF) in production so refresh tokens survive restarts.

var app = builder.Build();
app.UseIdentityServer();
app.UseAuthorization();
```

## Client side (ASP.NET Core)
```csharp
.AddOpenIdConnect("oidc", o =>
{
    o.Authority = "https://identity.example.com";
    o.ClientId = "web.app";
    o.ClientSecret = "secret";
    o.ResponseType = "code";
    o.Scope.Add("api1");
    o.Scope.Add("offline_access");
    o.SaveTokens = true;
});
builder.Services.AddOpenIdConnectAccessTokenManagement(); // Duende.AccessTokenManagement.OpenIdConnect
builder.Services.AddUserAccessTokenHttpClient("api", configureClient: c => c.BaseAddress = new("https://api.example.com"));
```
AccessTokenManagement refreshes tokens automatically, saves the rotated refresh token back into the session, and synchronizes concurrent refreshes.
