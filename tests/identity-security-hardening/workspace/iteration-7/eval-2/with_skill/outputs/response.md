# Hardening the `web.app` client (RFC 9700)

## Issues found
| Issue | Risk | Fix |
|---|---|---|
| `GrantTypes.CodeAndClientCredentials` | Mixes user-delegated and machine (M2M) flows in one client; a leaked secret gives app-level tokens with no user | `GrantTypes.Code` only (give M2M work its own client) |
| `RequirePkce = false` | Authorization code interception and injection (RFC 9700 §2.1.1 requires PKCE) | `RequirePkce = true` (the default; never turn it off) |
| Wildcard `https://*.example.com/...` redirect / post-logout URIs | Open redirector; any subdomain takeover steals codes | Exact, fully qualified URIs |
| `AccessTokenLifetime = 28800` (8 h) | Large replay window for a stolen token | 300 s (5 min) and use refresh tokens |
| `RefreshTokenUsage = ReUse` | Stolen refresh token stays usable; no replay detection | `OneTimeOnly` (rotation) |
| Sliding refresh tokens, 30-day absolute | Session can be extended almost forever | `Absolute` expiration, 24 h |
| Hardcoded secret `"SuperSecret123"` | In git history; weak | Load from config/vault (or better: `private_key_jwt`) |
| Empty `AllowedCorsOrigins` | Fine for server-side app (no CORS needed) | Leave empty |

## Hardened client

```csharp
var webAppSecret = builder.Configuration["ClientSecrets:WebApp"]
    ?? throw new InvalidOperationException("ClientSecrets:WebApp is not configured");

new Client
{
    ClientId = "web.app",
    ClientName = "Main Web Application",

    // Interactive user login only: authorization code + PKCE
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    AllowPlainTextPkce = false,   // S256 only

    // Secret from configuration / Key Vault, never a literal
    ClientSecrets = { new Secret(webAppSecret.Sha256()) },

    // Exact match: no wildcards
    RedirectUris = { "https://app.example.com/signin-oidc" },
    PostLogoutRedirectUris = { "https://app.example.com/signout-callback-oidc" },
    FrontChannelLogoutUri = null,

    AllowedScopes = { "openid", "profile", "email", "catalog.read", "catalog.write" },

    // Short-lived tokens
    AccessTokenLifetime = 300,      // 5 minutes
    IdentityTokenLifetime = 300,

    // Rotating, absolutely bounded refresh tokens
    AllowOfflineAccess = true,
    RefreshTokenUsage = TokenUsage.OneTimeOnly,
    RefreshTokenExpiration = TokenExpiration.Absolute,
    AbsoluteRefreshTokenLifetime = 86400,   // 24 hours
    SlidingRefreshTokenLifetime = 3600,

    // End refresh tokens when the user's session ends
    CoordinateLifetimeWithUserSession = true,

    // Server-side web app: no browser CORS calls to the token endpoint
    AllowedCorsOrigins = { }
}
```

If you really host the app on several subdomains, list each one explicitly:
```csharp
RedirectUris =
{
    "https://app.example.com/signin-oidc",
    "https://admin.example.com/signin-oidc"
}
```
For truly dynamic tenants, use a custom `IRedirectUriValidator` that checks a trusted tenant registry. Never use a pattern.

If `web.app` also needs to call APIs with no user present, register a separate client:
```csharp
new Client
{
    ClientId = "web.app.backend",
    AllowedGrantTypes = GrantTypes.ClientCredentials,
    ClientSecrets = { new Secret(builder.Configuration["ClientSecrets:WebAppBackend"]!.Sha256()) },
    AllowedScopes = { "catalog.read" }
}
```

## Further recommended steps
- **Stronger client authentication:** move to `private_key_jwt` (RFC 7523) or mTLS so no shared secret goes over the wire.
- **PAR:** `RequirePushedAuthorization = true` keeps authorize parameters out of the front channel.
- **DPoP** (`RequireDPoP = true`) to sender-constrain tokens, if your client libraries support it.
- **Client side:** make sure the ASP.NET Core OIDC handler uses `ResponseType = "code"` and `UsePkce = true` (the default), and that APIs validate the audience.
- The 5-minute access token means the app will refresh often. Use `Duende.AccessTokenManagement` so this happens automatically.
