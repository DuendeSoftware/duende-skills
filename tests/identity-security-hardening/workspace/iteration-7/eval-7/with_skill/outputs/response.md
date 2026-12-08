# IdentityServer security audit

Target: `IdentityServer.csproj` (net10.0, Duende.IdentityServer 8.0.0), `Program.cs`, `appsettings.json`. Checked against the Production Security Checklist.

## Findings

| # | Area | Finding | Severity | Fix |
|---|---|---|---|---|
| 1 | Keys | `AddDeveloperSigningCredential()` in production: unprotected local key file, never rotated, differs per instance | Critical | Automatic key management (ES256 + RS256), `DataProtectKeys = true`, durable shared Data Protection |
| 2 | Clients | `spa.legacy` uses **implicit flow** + `AllowAccessTokensViaBrowser` | Critical | Code + PKCE, public client (BFF recommended) |
| 3 | Clients | `web.app` **`RequirePkce = false`** | Critical | `RequirePkce = true` |
| 4 | Clients | `web.app` **wildcard redirect/post-logout URIs** (`https://*.example.com/...`) | Critical | Exact URIs |
| 5 | Clients | `web.app` uses `CodeAndClientCredentials` (user + M2M flows mixed) | High | `GrantTypes.Code` |
| 6 | Clients | **Hardcoded secrets** (`SuperSecret123`, `WorkerSecret!`, `InternalSecret`), weak, in git history; appsettings.json also has committed secret values | High | Load from secret store, fail fast if missing; **rotate all** |
| 7 | Tokens | `web.app` access token **8 h** | High | 300 s |
| 8 | Tokens | `web.app` `RefreshTokenUsage.ReUse`, sliding, 30-day absolute | High | `OneTimeOnly`, absolute, 24 h, coordinate with session |
| 9 | Transport | No HTTPS redirection, no HSTS, no ForwardedHeaders though a proxy (10.0.0.1) is configured → `http://` issuer risk | High | ForwardedHeaders with KnownProxies, `UseHttpsRedirection` (308), HSTS 1y + subdomains + preload, `IssuerUri` from config |
| 10 | Transport | No TLS minimum on Kestrel | Medium | TLS 1.2/1.3 (if Kestrel terminates TLS; otherwise enforce at proxy) |
| 11 | CSP | No CSP / X-Frame-Options on login/consent UI → XSS, clickjacking | High | CSP middleware with `frame-ancestors 'none'`, `object-src 'none'`, XFO DENY, nosniff, Referrer-Policy |
| 12 | Rate limiting | None on `/connect/token`/`/connect/authorize` | High | Global limiter partitioned by path + IP, before `UseIdentityServer` |
| 13 | Events | Events not enabled → no audit trail | Medium | Raise success/failure/error/information events |
| 14 | Sessions | Sliding cookie, no server-side sessions, no back-channel logout | Medium | `CookieLifetime` 8 h, no sliding, `AddServerSideSessions`, back-channel logout, coordinated lifetimes |
| 15 | Tokens/Audience | Only `ApiScope`s, no `ApiResource`s → tokens have no API-specific `aud` | Medium | Add `ApiResource`s; APIs validate audience |
| 16 | Clients | `internal.api.consumer` & `background.worker` use shared secrets | Medium | Prefer `private_key_jwt`/mTLS; reference tokens for internal API |
| 17 | Hosting | `AllowedHosts: "*"` | Low | Restrict to `identity.example.com` |
| 18 | Supply chain | No SBOM/vuln scanning | Low | Import CycloneDX SBOM (`sbom/bom.cdx.json` in the nupkg, IdentityServer 8.1+), upgrade to 8.1 |
| 19 | Clients | `native.app` | OK | Already code + PKCE, public, OneTimeOnly, 300 s. Add `RefreshTokenExpiration = Absolute` |

## Hardened Program.cs

```csharp
using System.Net;
using System.Security.Authentication;
using System.Security.Cryptography.X509Certificates;
using System.Threading.RateLimiting;
using Duende.IdentityServer;
using Duende.IdentityServer.Configuration;
using Duende.IdentityServer.Models;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.IdentityModel.Tokens;
using Serilog;

var builder = WebApplication.CreateBuilder(args);
var config = builder.Configuration;

builder.Host.UseSerilog((ctx, lc) => lc
    .WriteTo.Console()
    .ReadFrom.Configuration(ctx.Configuration));

static string Secret(IConfiguration c, string key) =>
    c[key] is { Length: >= 32 } v ? v
        : throw new InvalidOperationException($"{key} missing or shorter than 32 chars");

// ---------- Transport ----------
builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
    o.KnownNetworks.Clear();
    o.KnownProxies.Clear();
    o.KnownProxies.Add(IPAddress.Parse(config["ReverseProxy:ProxyAddress"]!));
    o.ForwardLimit = 1;
});
builder.Services.AddHsts(o =>
{
    o.MaxAge = TimeSpan.FromDays(365);
    o.IncludeSubDomains = true;
    o.Preload = true;
});
builder.Services.AddHttpsRedirection(o =>
{
    o.RedirectStatusCode = StatusCodes.Status308PermanentRedirect;
    o.HttpsPort = 443;
});
builder.WebHost.ConfigureKestrel(k => k.ConfigureHttpsDefaults(h =>
    h.SslProtocols = SslProtocols.Tls12 | SslProtocols.Tls13));

// ---------- Data Protection (shared, durable, encrypted) ----------
builder.Services.AddDataProtection()
    .PersistKeysToFileSystem(new DirectoryInfo(config["DataProtection:KeyPath"] ?? "/var/identity/dp-keys"))
    .ProtectKeysWithCertificate(X509CertificateLoader.LoadPkcs12FromFile(
        config["DataProtection:CertificatePath"]!, config["DataProtection:CertificatePassword"]))
    .SetApplicationName("identity-server");

// ---------- Rate limiting (global limiter = only one that reaches /connect/*) ----------
builder.Services.AddRateLimiter(o =>
{
    o.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    o.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(ctx =>
    {
        var ip = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
        var path = ctx.Request.Path.Value ?? "/";
        if (path.StartsWith("/connect/token", StringComparison.OrdinalIgnoreCase))
            return RateLimitPartition.GetSlidingWindowLimiter($"token:{ip}", _ => new SlidingWindowRateLimiterOptions
                { PermitLimit = 20, Window = TimeSpan.FromMinutes(1), SegmentsPerWindow = 4, QueueLimit = 0 });
        if (path.StartsWith("/connect/authorize", StringComparison.OrdinalIgnoreCase))
            return RateLimitPartition.GetFixedWindowLimiter($"authorize:{ip}", _ => new FixedWindowRateLimiterOptions
                { PermitLimit = 10, Window = TimeSpan.FromMinutes(1), QueueLimit = 0 });
        return RateLimitPartition.GetNoLimiter("unlimited");
    });
    o.AddPolicy("login-page", ctx => RateLimitPartition.GetFixedWindowLimiter(
        ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown",
        _ => new FixedWindowRateLimiterOptions { PermitLimit = 10, Window = TimeSpan.FromMinutes(1) }));
});

// ---------- IdentityServer ----------
builder.Services.AddIdentityServer(options =>
    {
        options.IssuerUri = config["IdentityServer:IssuerUri"];

        // Events (audit trail)
        options.Events.RaiseSuccessEvents = true;
        options.Events.RaiseFailureEvents = true;
        options.Events.RaiseErrorEvents = true;
        options.Events.RaiseInformationEvents = true;

        // Keys
        options.KeyManagement.Enabled = true;
        options.KeyManagement.RotationInterval = TimeSpan.FromDays(90);
        options.KeyManagement.PropagationTime = TimeSpan.FromDays(14);
        options.KeyManagement.RetentionDuration = TimeSpan.FromDays(14);
        options.KeyManagement.DeleteRetiredKeys = true;
        options.KeyManagement.DataProtectKeys = true;
        options.KeyManagement.KeyPath = config["IdentityServer:KeyPath"] ?? "/var/identity/keys";
        options.KeyManagement.SigningAlgorithms = new[]
        {
            new SigningAlgorithmOptions(SecurityAlgorithms.EcdsaSha256),
            new SigningAlgorithmOptions(SecurityAlgorithms.RsaSha256) { UseX509Certificate = true }
        };

        // Sessions
        options.Authentication.CookieLifetime = TimeSpan.FromHours(8);
        options.Authentication.CookieSlidingExpiration = false;
        options.Authentication.CoordinateClientLifetimesWithUserSession = true;
        options.ServerSideSessions.RemoveExpiredSessions = true;
        options.ServerSideSessions.RemoveExpiredSessionsFrequency = TimeSpan.FromMinutes(10);
        options.ServerSideSessions.ExpiredSessionsTriggerBackchannelLogout = true;
    })
    // REMOVED: .AddDeveloperSigningCredential()
    .AddServerSideSessions()   // use AddOperationalStore (EF) for multi-instance persistence
    .AddInMemoryIdentityResources(new List<IdentityResource>
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile(),
        new IdentityResources.Email()
    })
    .AddInMemoryApiScopes(new List<ApiScope>
    {
        new ApiScope("catalog.read", "Read access to the catalog"),
        new ApiScope("catalog.write", "Write access to the catalog"),
        new ApiScope("orders.manage", "Manage orders"),
        new ApiScope("internal-api", "Internal API access")
    })
    .AddInMemoryApiResources(new List<ApiResource>
    {
        new ApiResource("catalog-api", "Product Catalog") { Scopes = { "catalog.read", "catalog.write" } },
        new ApiResource("orders-api", "Order Management") { Scopes = { "orders.manage" } },
        new ApiResource("internal-api", "Internal API") { Scopes = { "internal-api" } }
    })
    .AddInMemoryClients(new List<Client>
    {
        new Client
        {
            ClientId = "web.app",
            ClientName = "Main Web Application",
            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            ClientSecrets = { new Secret(Secret(config, "ClientSecrets:WebApp").Sha256()) },
            RedirectUris = { "https://app.example.com/signin-oidc" },
            PostLogoutRedirectUris = { "https://app.example.com/signout-callback-oidc" },
            BackChannelLogoutUri = "https://app.example.com/bff/backchannel",
            BackChannelLogoutSessionRequired = true,
            AllowedScopes = { "openid", "profile", "email", "catalog.read", "catalog.write" },
            AllowOfflineAccess = true,
            AccessTokenLifetime = 300,
            IdentityTokenLifetime = 300,
            RefreshTokenUsage = TokenUsage.OneTimeOnly,
            RefreshTokenExpiration = TokenExpiration.Absolute,
            AbsoluteRefreshTokenLifetime = 28800,
            CoordinateLifetimeWithUserSession = true
        },
        new Client
        {
            ClientId = "spa.legacy",
            ClientName = "Legacy SPA",
            AllowedGrantTypes = GrantTypes.Code,      // was Implicit
            RequirePkce = true,
            RequireClientSecret = false,
            // AllowAccessTokensViaBrowser removed
            RedirectUris = { "https://spa.example.com/callback" },
            PostLogoutRedirectUris = { "https://spa.example.com" },
            AllowedScopes = { "openid", "profile", "catalog.read" },
            AllowedCorsOrigins = { "https://spa.example.com" },
            AccessTokenLifetime = 300
        },
        new Client
        {
            ClientId = "background.worker",
            ClientName = "Background Processing Service",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret(Secret(config, "ClientSecrets:BackgroundWorker").Sha256()) },
            AllowedScopes = { "internal-api", "orders.manage" },
            AccessTokenLifetime = 900
        },
        new Client
        {
            ClientId = "internal.api.consumer",
            ClientName = "Internal API Consumer",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret(Secret(config, "ClientSecrets:InternalService").Sha256()) },
            AllowedScopes = { "internal-api" },
            AccessTokenType = AccessTokenType.Reference,  // revocable; API uses introspection
            AccessTokenLifetime = 900
        },
        new Client
        {
            ClientId = "native.app",
            ClientName = "Mobile Application",
            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            RequireClientSecret = false,
            RedirectUris = { "com.example.app:/callback", "https://app.example.com/callback" },
            AllowedScopes = { "openid", "profile", "catalog.read" },
            AllowOfflineAccess = true,
            RefreshTokenUsage = TokenUsage.OneTimeOnly,
            RefreshTokenExpiration = TokenExpiration.Absolute,
            AbsoluteRefreshTokenLifetime = 86400 * 7,
            AccessTokenLifetime = 300,
            CoordinateLifetimeWithUserSession = true
        }
    });

builder.Services.AddRazorPages();

var app = builder.Build();

app.UseForwardedHeaders();                 // first
if (!app.Environment.IsDevelopment()) app.UseHsts();
app.UseHttpsRedirection();

// CSP + security headers for UI pages
app.Use(async (ctx, next) =>
{
    var p = ctx.Request.Path.Value ?? "";
    if (p.StartsWith("/account", StringComparison.OrdinalIgnoreCase) ||
        p.StartsWith("/consent", StringComparison.OrdinalIgnoreCase) ||
        p.StartsWith("/diagnostics", StringComparison.OrdinalIgnoreCase))
    {
        ctx.Response.Headers.Append("Content-Security-Policy",
            "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; " +
            "font-src 'self'; frame-ancestors 'none'; form-action 'self'; base-uri 'self'; object-src 'none'");
        ctx.Response.Headers.Append("X-Frame-Options", "DENY");
        ctx.Response.Headers.Append("X-Content-Type-Options", "nosniff");
        ctx.Response.Headers.Append("Referrer-Policy", "strict-origin-when-cross-origin");
    }
    await next();
});

app.UseStaticFiles();
app.UseRouting();
app.UseRateLimiter();                      // before UseIdentityServer
app.UseIdentityServer();
app.UseAuthorization();
app.MapRazorPages().RequireRateLimiting("login-page");

app.Run();
```

## appsettings.json

```json
{
  "Logging": { "LogLevel": { "Default": "Information", "Microsoft.AspNetCore": "Warning" } },
  "AllowedHosts": "identity.example.com",
  "IdentityServer": {
    "IssuerUri": "https://identity.example.com",
    "KeyPath": "/var/identity/keys"
  },
  "DataProtection": { "KeyPath": "/var/identity/dp-keys" },
  "ReverseProxy": { "ProxyAddress": "10.0.0.1" }
}
```
`ClientSecrets:*` and `DataProtection:Certificate*` come from environment variables or Key Vault / Secrets Manager, not from the file. The values previously committed (`super-secret-value-from-config`, `internal-service-secret-value`) and the literals in Program.cs are exposed. Rotate them.

## Follow-ups that need work outside this file
- **UI login events:** raise `UserLoginSuccessEvent`/`UserLoginFailureEvent` from the login page via `IEventService`; forward events to your SIEM with a custom `IEventSink` (note: it replaces the default logging sink).
- **APIs:** set `Audience` (`catalog-api`, …) and `ValidateAudience = true`; `internal-api` must use introspection (`AddOAuth2Introspection`) now that it gets reference tokens. That also needs an `ApiSecrets` entry on the `internal-api` resource.
- **SPA:** move the client app to `response_type=code`; ideally to a BFF (Duende.BFF) so no tokens are in the browser.
- **M2M:** move `background.worker`/`internal.api.consumer` to `private_key_jwt` or mTLS.
- **Persistence:** EF Core operational store for grants, keys and server-side sessions so all instances share state.
- **License (v8):** Automatic Key Management and Server-Side Sessions **throw at startup** if the license lacks the entitlement. Test with the production key in staging.
- **Package:** upgrade to IdentityServer 8.1 and import its CycloneDX SBOM into your SCA scanner.
- **Proxy:** if the proxy terminates TLS, enforce TLS 1.2+ there too and redirect HTTP→HTTPS at the proxy as well.

## Checklist status after the changes
| Control | Status |
|---|---|
| HTTPS redirect, HSTS ≥ 1y + subdomains, TLS 1.2+, ForwardedHeaders restricted | ✅ |
| Automatic key mgmt, DataProtectKeys, durable DP, propagation ≥ 24 h, ES256/RS256 | ✅ |
| Access tokens ≤ 300 s (interactive), OneTimeOnly refresh | ✅ |
| Audience validation | ✅ IdentityServer side / ⚠️ API changes needed |
| PKCE everywhere, no implicit, no wildcards, secrets from config | ✅ |
| Asymmetric M2M auth | ⚠️ Recommended follow-up |
| CORS per client, no AllowAnyOrigin | ✅ |
| CSP frame-ancestors/object-src, X-Frame-Options | ✅ |
| Non-sliding cookie, server-side sessions + back-channel, coordinated lifetimes | ✅ |
| Token endpoint rate limited | ✅ |
| Failure/error events | ✅ (UI events: follow-up) |
| SBOM | ⚠️ Follow-up |
