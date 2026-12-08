# Hardening the `web.app` client (RFC 9700)

## Problems

| Issue | Risk | Fix |
|---|---|---|
| `GrantTypes.CodeAndClientCredentials` | One client is both user-delegated and machine identity. A leaked secret gives app-level tokens with no user context. This breaks least privilege. | `GrantTypes.Code` only. If you need M2M, create a separate client. |
| `RequirePkce = false` | Authorization code injection and interception. RFC 9700 requires PKCE for confidential clients too. | `RequirePkce = true` (S256 only) |
| Wildcard redirect URIs | Open redirects and code/token theft through any subdomain, including a subdomain takeover. RFC 9700 requires exact string matching. | Exact, fully qualified URIs |
| 8 hour access token | A long replay window for stolen bearer tokens | 5 to 15 minutes, renewed with refresh tokens |
| `TokenUsage.ReUse` | A stolen refresh token can be replayed for its whole lifetime | `OneTimeOnly` (rotation) |
| Sliding refresh, 30 days absolute | Very long-lived credential | Shorter absolute lifetime and a sliding window |
| Weak hard-coded secret `"SuperSecret123"` | Guessable, and stored in source | High-entropy secret from config or a vault. Better still, `private_key_jwt`. |
| Empty `AllowedCorsOrigins` on a server-side app | Fine. Leave it out. | Remove |

## Hardened configuration

```csharp
new Client
{
    ClientId = "web.app",
    ClientName = "Main Web Application",

    // Authorization code only. M2M access gets its own client.
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    AllowPlainTextPkce = false,

    // Confidential client: secret from secure configuration, never a literal
    RequireClientSecret = true,
    ClientSecrets =
    {
        new Secret(builder.Configuration["ClientSecrets:WebApp"]!.Sha256())
    },

    // Exact-match redirect URIs only (RFC 9700 §4.1.3)
    RedirectUris = { "https://app.example.com/signin-oidc" },
    PostLogoutRedirectUris = { "https://app.example.com/signout-callback-oidc" },
    FrontChannelLogoutUri = "https://app.example.com/signout-oidc",

    AllowedScopes = { "openid", "profile", "email", "catalog.read", "catalog.write" },

    // Short-lived access tokens
    AccessTokenLifetime = 600,          // 10 minutes
    IdentityTokenLifetime = 300,
    AuthorizationCodeLifetime = 60,

    // Refresh tokens: rotated, bounded lifetime
    AllowOfflineAccess = true,
    RefreshTokenUsage = TokenUsage.OneTimeOnly,
    RefreshTokenExpiration = TokenExpiration.Sliding,
    SlidingRefreshTokenLifetime = 86400,     // 1 day idle
    AbsoluteRefreshTokenLifetime = 1209600,  // 14 days max
    UpdateAccessTokenClaimsOnRefresh = true,

    // Don't put tokens in the browser for a server-side app
    AllowAccessTokensViaBrowser = false,

    // Optional extra hardening
    RequirePushedAuthorization = true,   // PAR (needs Business edition or higher)
    // RequireDPoP = true,               // sender-constrained tokens, if the app supports it
    RequireConsent = false,
},
```

If the app also called APIs as itself with client credentials, add a separate client:

```csharp
new Client
{
    ClientId = "web.app.backend",
    AllowedGrantTypes = GrantTypes.ClientCredentials,
    ClientSecrets = { new Secret(builder.Configuration["ClientSecrets:WebAppBackend"]!.Sha256()) },
    AllowedScopes = { "catalog.read" }, // only what it needs
    AccessTokenLifetime = 900
}
```

## Notes

- **Several subdomains.** List each redirect URI explicitly. If tenants are dynamic, use a custom `IRedirectUriValidator` that checks against a store of registered tenants. Don't use wildcards.
- **Refresh token rotation.** With `OneTimeOnly`, two parallel refreshes can race. Make the client serialize them. ASP.NET Core with `Duende.AccessTokenManagement` does. On a transient failure you can allow a short grace period, using `RefreshTokenOptions` / `PersistentGrantOptions` in newer versions.
- **Client side.** Make sure the OIDC handler sends PKCE (`options.UsePkce = true`, the default in ASP.NET Core), uses `ResponseType = "code"`, and saves tokens server-side.
- **Strongest client authentication.** Prefer `private_key_jwt` (`SecretTypes.JsonWebKey`) or mTLS over shared secrets.
