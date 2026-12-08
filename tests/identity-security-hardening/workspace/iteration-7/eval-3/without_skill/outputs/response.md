# Migrate `spa.legacy` off implicit flow, and move secrets out of code

## 1. `spa.legacy`: implicit → authorization code + PKCE

The implicit flow returns tokens in the URL fragment. They end up in browser history, Referer headers and logs, and there is no way to bind them to the client. OAuth 2.0 Security BCP (RFC 9700) and OAuth 2.1 deprecate it.

There are two options:

- **Recommended: the BFF pattern.** The SPA keeps no tokens. A backend (for example Duende.BFF) is a confidential client and gives the browser a secure, HttpOnly, SameSite cookie. That client then looks like `web.app` (Code + PKCE + secret).
- **Acceptable: a public client using code + PKCE in the browser.** Use it when you can't add a backend.

Public-client version:

```csharp
new Client
{
    ClientId = "spa.legacy",
    ClientName = "Legacy SPA",

    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    AllowPlainTextPkce = false,
    RequireClientSecret = false,          // public client: it can't keep a secret

    RedirectUris = { "https://spa.example.com/callback" },
    PostLogoutRedirectUris = { "https://spa.example.com" },
    AllowedCorsOrigins = { "https://spa.example.com" },   // the token endpoint is called from JS

    AllowedScopes = { "openid", "profile", "catalog.read" },

    AllowAccessTokensViaBrowser = false,  // no longer needed: tokens come from the token endpoint
    AccessTokenLifetime = 300,

    // If refresh tokens are needed in the browser: one-time use, short lifetimes
    AllowOfflineAccess = false,
    // AllowOfflineAccess = true,
    // RefreshTokenUsage = TokenUsage.OneTimeOnly,
    // RefreshTokenExpiration = TokenExpiration.Sliding,
    // SlidingRefreshTokenLifetime = 3600,
    // AbsoluteRefreshTokenLifetime = 28800,

    // Optional: bind tokens to the browser's key
    // RequireDPoP = true,
},
```

SPA-side change (oidc-client-ts example):

```ts
const mgr = new UserManager({
  authority: "https://identity.example.com",
  client_id: "spa.legacy",
  redirect_uri: "https://spa.example.com/callback",
  post_logout_redirect_uri: "https://spa.example.com",
  response_type: "code",          // was "id_token token"
  scope: "openid profile catalog.read",
  // PKCE is automatic with response_type=code
});
```

## 2. Secrets loaded from configuration

Add the missing key to `appsettings.json`, without a real value. Real values come from user-secrets locally, and from environment variables, Key Vault or AWS Secrets Manager in production.

```json
"ClientSecrets": {
  "WebApp": "",
  "BackgroundWorker": "",
  "InternalService": ""
}
```

Set them outside source control:

```bash
dotnet user-secrets set "ClientSecrets:WebApp" "<random 32+ bytes>"
dotnet user-secrets set "ClientSecrets:BackgroundWorker" "<random 32+ bytes>"
# production: env vars ClientSecrets__WebApp, ClientSecrets__BackgroundWorker, or a vault provider
```

> The current `appsettings.json` has plaintext secret values committed. Remove them from the file, rotate them, and treat them as compromised.

Program.cs changes:

```csharp
var config = builder.Configuration;

static string RequiredSecret(IConfiguration config, string key) =>
    config[key] is { Length: > 0 } v
        ? v
        : throw new InvalidOperationException($"Missing required configuration value '{key}'.");

var webAppSecret          = RequiredSecret(config, "ClientSecrets:WebApp");
var backgroundWorkerSecret = RequiredSecret(config, "ClientSecrets:BackgroundWorker");

// ...

new Client
{
    ClientId = "web.app",
    // ...
    ClientSecrets = { new Secret(webAppSecret.Sha256()) },
    // ...
},

new Client
{
    ClientId = "background.worker",
    ClientName = "Background Processing Service",
    AllowedGrantTypes = GrantTypes.ClientCredentials,
    ClientSecrets = { new Secret(backgroundWorkerSecret.Sha256()) },
    AllowedScopes = { "internal-api", "orders.manage" },
    AccessTokenLifetime = 3600
},
```

The app fails fast at startup if a secret is missing, so it never runs with an empty secret.

`internal.api.consumer` also has a literal (`"InternalSecret"`), and `appsettings.json` already has `ClientSecrets:InternalService`. Wire it the same way.

## Further recommendations

- For M2M clients, prefer `private_key_jwt` (asymmetric client authentication) over shared secrets. Then IdentityServer stores only a public key.
- In production, store clients in a database (the EF Core configuration store) with hashed secrets, instead of in-memory registration.
- Use high-entropy secrets (32+ random bytes) and rotate them on a schedule. IdentityServer supports several secrets per client, which allows zero-downtime rotation. Set `Expiration` on the old secret.
- While you're in this file, the `web.app` client still has `RequirePkce = false`, wildcard redirect URIs, an 8-hour access token lifetime and `CodeAndClientCredentials`. Those are worth fixing next.
