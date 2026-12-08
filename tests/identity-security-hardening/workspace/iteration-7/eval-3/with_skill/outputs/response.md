# Migrating `spa.legacy` off implicit flow, and moving secrets to configuration

## 1. `spa.legacy`: implicit → authorization code + PKCE

Implicit flow is deprecated by RFC 9700. Tokens come back in the URL fragment, where they leak through browser history, referrer headers and logs, and there is no sender constraint or refresh-token rotation. `AllowAccessTokensViaBrowser = true` makes it worse.

**Recommended architecture: BFF.** Keep tokens out of the browser altogether. The SPA talks to its own backend (Duende.BFF) using a secure HttpOnly SameSite cookie; the backend is a *confidential* code+PKCE client. If you can't add a backend yet, the minimum is a public code+PKCE client (shown second).

### Option A (recommended): BFF, confidential client
```csharp
new Client
{
    ClientId = "spa.bff",
    ClientName = "SPA (BFF)",
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    ClientSecrets = { new Secret(spaBffSecret.Sha256()) },

    RedirectUris = { "https://spa.example.com/signin-oidc" },
    PostLogoutRedirectUris = { "https://spa.example.com/signout-callback-oidc" },
    BackChannelLogoutUri = "https://spa.example.com/bff/backchannel",

    AllowedScopes = { "openid", "profile", "catalog.read" },
    AllowOfflineAccess = true,
    RefreshTokenUsage = TokenUsage.OneTimeOnly,
    RefreshTokenExpiration = TokenExpiration.Absolute,
    AbsoluteRefreshTokenLifetime = 86400,
    AccessTokenLifetime = 300,
    CoordinateLifetimeWithUserSession = true,

    // Token requests come from the BFF server, not the browser → no CORS needed
    AllowedCorsOrigins = { }
}
```

### Option B (minimum): public SPA client with code + PKCE
```csharp
new Client
{
    ClientId = "spa.legacy",
    ClientName = "Legacy SPA",

    AllowedGrantTypes = GrantTypes.Code,   // was Implicit
    RequirePkce = true,
    AllowPlainTextPkce = false,
    RequireClientSecret = false,           // public client: PKCE is the only protection

    // Removed: AllowAccessTokensViaBrowser = true (only needed for implicit)

    RedirectUris = { "https://spa.example.com/callback" },
    PostLogoutRedirectUris = { "https://spa.example.com" },

    AllowedScopes = { "openid", "profile", "catalog.read" },

    // The browser now calls /connect/token → exact origin needed for CORS
    AllowedCorsOrigins = { "https://spa.example.com" },

    AccessTokenLifetime = 300,
    // If you allow refresh tokens in the browser, rotate them and keep them short
    AllowOfflineAccess = false
}
```
On the SPA side, switch your OIDC library (e.g. oidc-client-ts) to `response_type: "code"`; it does PKCE automatically. Roll it out by deploying the new SPA code and the client change together. Implicit and code can't be combined on one client, so either cut over in one release or register the new config under a new ClientId and retire `spa.legacy` afterwards.

## 2. & 3. Secrets out of source code

`"WorkerSecret!"` and `"SuperSecret123"` are literals in Program.cs, so they live in git history for good. **Treat both as compromised: rotate them**, don't just move them.

### appsettings.json: structure only, no real values
```json
{
  "ClientSecrets": {
    "WebApp": "",
    "BackgroundWorker": "",
    "InternalService": ""
  }
}
```
Put the real values in a secret store: user-secrets locally (`dotnet user-secrets set "ClientSecrets:BackgroundWorker" "<value>"`), and in production environment variables (`ClientSecrets__BackgroundWorker`), Azure Key Vault or AWS Secrets Manager. The existing `appsettings.json` already contains real-looking secret values (`super-secret-value-from-config`, `internal-service-secret-value`). Take those out of the committed file too.

### Program.cs
```csharp
static string RequiredSecret(IConfiguration config, string key) =>
    config[key] is { Length: >= 32 } value
        ? value
        : throw new InvalidOperationException($"{key} is missing or shorter than 32 characters");

var webAppSecret          = RequiredSecret(builder.Configuration, "ClientSecrets:WebApp");
var backgroundWorkerSecret = RequiredSecret(builder.Configuration, "ClientSecrets:BackgroundWorker");
var internalServiceSecret  = RequiredSecret(builder.Configuration, "ClientSecrets:InternalService");

// web.app
ClientSecrets = { new Secret(webAppSecret.Sha256()) },

// background.worker
ClientSecrets = { new Secret(backgroundWorkerSecret.Sha256()) },

// internal.api.consumer (same problem: "InternalSecret" literal)
ClientSecrets = { new Secret(internalServiceSecret.Sha256()) },
```
Failing fast on a missing or short secret stops the server from starting with a null or empty secret.

### Rotation without downtime
Register old and new secrets together, update the callers, then remove the old one:
```csharp
ClientSecrets =
{
    new Secret(backgroundWorkerSecret.Sha256()),
    new Secret(backgroundWorkerSecretNext.Sha256())
}
```

### Better still: no shared secret at all
For M2M clients like `background.worker`, use `private_key_jwt` (RFC 7523) or mTLS. The client signs an assertion with its private key; IdentityServer only stores the public key (`SecretTypes.JsonWebKey` or X509 certificate), so there is nothing to leak from IdentityServer config.

## Other issues I noticed (not changed here)
`web.app` still has `RequirePkce = false`, wildcard redirect URIs, `CodeAndClientCredentials`, an 8-hour access token and `ReUse` refresh tokens; and the server still uses `AddDeveloperSigningCredential()`. These should be fixed next.
