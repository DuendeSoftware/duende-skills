# IdentityServer security audit

I don't have access to the "identity-security-hardening" skill's checklist, so this audit uses a standard production checklist: OAuth 2.0 Security BCP (RFC 9700), OAuth 2.1 and the Duende production guidance.

## Findings

| # | Area | Finding | Severity |
|---|---|---|---|
| 1 | Signing keys | `AddDeveloperSigningCredential()`: a key file on local disk, different on every node, never rotated | Critical |
| 2 | Secrets | Client secrets are hard-coded literals (`SuperSecret123`, `WorkerSecret!`, `InternalSecret`), and plaintext secrets are committed in `appsettings.json` | Critical |
| 3 | spa.legacy | Implicit flow, access tokens through the browser | High |
| 4 | web.app | `RequirePkce = false` | High |
| 5 | web.app | Wildcard redirect and post-logout URIs | High |
| 6 | web.app | `CodeAndClientCredentials` mixes user and machine identity | High |
| 7 | web.app | 8 hour access tokens; refresh tokens reused, sliding, 30 days | High |
| 8 | Transport | No HTTPS redirection, HSTS or forwarded headers, but it runs behind a proxy at 10.0.0.1; issuer not pinned | High |
| 9 | Data Protection | Not configured: no shared key ring, so a multi-node deployment breaks and keys are not protected at rest | High |
| 10 | Headers | No CSP, frame protection or nosniff on the login and consent UI | Medium |
| 11 | Abuse | No rate limiting on the token and authorize endpoints | Medium |
| 12 | Auditing | IdentityServer events not enabled | Medium |
| 13 | Hosting | `AllowedHosts: "*"` | Low |
| 14 | Sessions | No server-side sessions or back-channel logout; cookie lifetime at default sliding | Medium |
| 15 | native.app | Fine (PKCE, public, one-time refresh), but refresh token lifetimes are unset (default 30 days absolute and 15 days sliding) | Low |
| 16 | Packages | `Duende.IdentityServer` 8.0.0 and the Google package: keep up to date with patch releases. Google is referenced but not configured, so remove it if it's unused | Low |

## Fixed `Program.cs`

```csharp
using System.Net;
using System.Threading.RateLimiting;
using Duende.IdentityServer;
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

static string Required(IConfiguration c, string key) =>
    c[key] is { Length: > 0 } v ? v : throw new InvalidOperationException($"Missing configuration '{key}'.");

// ---------- Reverse proxy ----------
builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto | ForwardedHeaders.XForwardedHost;
    o.KnownProxies.Clear();
    o.KnownNetworks.Clear();
    o.KnownProxies.Add(IPAddress.Parse(Required(config, "ReverseProxy:ProxyAddress")));
    o.ForwardLimit = 1;
});

builder.Services.AddHsts(o =>
{
    o.MaxAge = TimeSpan.FromDays(730);
    o.IncludeSubDomains = true;
    o.Preload = true;
});
builder.Services.AddHttpsRedirection(o => o.RedirectStatusCode = StatusCodes.Status308PermanentRedirect);

// ---------- Data Protection (shared across nodes) ----------
builder.Services.AddDataProtection()
    .SetApplicationName("identity.example.com")
    .PersistKeysToFileSystem(new DirectoryInfo(config["DataProtection:KeyPath"] ?? "/var/identity/dp-keys"));
    // .ProtectKeysWithCertificate(...) / key vault in production

// ---------- Rate limiting ----------
builder.Services.AddRateLimiter(o =>
{
    o.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    o.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(ctx =>
    {
        var ip = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
        var path = ctx.Request.Path;
        if (path.StartsWithSegments("/connect/token"))
            return RateLimitPartition.GetSlidingWindowLimiter("t:" + ip, _ => new() { PermitLimit = 20, Window = TimeSpan.FromMinutes(1), SegmentsPerWindow = 6 });
        if (path.StartsWithSegments("/connect/authorize"))
            return RateLimitPartition.GetSlidingWindowLimiter("a:" + ip, _ => new() { PermitLimit = 10, Window = TimeSpan.FromMinutes(1), SegmentsPerWindow = 6 });
        if (path.StartsWithSegments("/Account/Login") && HttpMethods.IsPost(ctx.Request.Method))
            return RateLimitPartition.GetFixedWindowLimiter("l:" + ip, _ => new() { PermitLimit = 10, Window = TimeSpan.FromMinutes(1) });
        return RateLimitPartition.GetNoLimiter("none");
    });
});

// ---------- IdentityServer ----------
builder.Services.AddIdentityServer(options =>
    {
        options.IssuerUri = Required(config, "IdentityServer:IssuerUri");

        options.Events.RaiseErrorEvents = true;
        options.Events.RaiseFailureEvents = true;
        options.Events.RaiseInformationEvents = true;
        options.Events.RaiseSuccessEvents = true;

        // Automatic key management (Business+)
        options.KeyManagement.Enabled = true;
        options.KeyManagement.SigningAlgorithms = new[]
        {
            new SigningAlgorithmOptions(SecurityAlgorithms.EcdsaSha256),
            new SigningAlgorithmOptions(SecurityAlgorithms.RsaSha256)
        };
        options.KeyManagement.RotationInterval = TimeSpan.FromDays(90);
        options.KeyManagement.PropagationTime = TimeSpan.FromDays(14);
        options.KeyManagement.RetentionDuration = TimeSpan.FromDays(14);

        // Session cookie
        options.Authentication.CookieLifetime = TimeSpan.FromHours(8);
        options.Authentication.CookieSlidingExpiration = false;

        options.ServerSideSessions.RemoveExpiredSessions = true;
        options.ServerSideSessions.RemoveExpiredSessionsFrequency = TimeSpan.FromMinutes(10);
        options.ServerSideSessions.ExpiredSessionsTriggerBackchannelLogout = true;

        // Reject request objects / PAR etc. as appropriate
        options.Endpoints.EnableJwtRequestUri = false;
    })
    .AddServerSideSessions()   // use EF operational store in production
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
    .AddInMemoryClients(new List<Client>
    {
        new Client
        {
            ClientId = "web.app",
            ClientName = "Main Web Application",
            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            AllowPlainTextPkce = false,
            ClientSecrets = { new Secret(Required(config, "ClientSecrets:WebApp").Sha256()) },

            RedirectUris = { "https://app.example.com/signin-oidc" },
            PostLogoutRedirectUris = { "https://app.example.com/signout-callback-oidc" },
            BackChannelLogoutUri = "https://app.example.com/bff/backchannel",

            AllowedScopes = { "openid", "profile", "email", "catalog.read", "catalog.write" },

            AccessTokenLifetime = 600,
            AllowOfflineAccess = true,
            RefreshTokenUsage = TokenUsage.OneTimeOnly,
            RefreshTokenExpiration = TokenExpiration.Sliding,
            SlidingRefreshTokenLifetime = 86400,
            AbsoluteRefreshTokenLifetime = 1209600,
            CoordinateLifetimeWithUserSession = true
        },

        // Migrated from implicit -> code + PKCE public client (ideally move to BFF)
        new Client
        {
            ClientId = "spa.legacy",
            ClientName = "Legacy SPA",
            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            RequireClientSecret = false,
            AllowAccessTokensViaBrowser = false,

            RedirectUris = { "https://spa.example.com/callback" },
            PostLogoutRedirectUris = { "https://spa.example.com" },
            AllowedCorsOrigins = { "https://spa.example.com" },

            AllowedScopes = { "openid", "profile", "catalog.read" },
            AccessTokenLifetime = 300
        },

        new Client
        {
            ClientId = "background.worker",
            ClientName = "Background Processing Service",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret(Required(config, "ClientSecrets:BackgroundWorker").Sha256()) },
            AllowedScopes = { "internal-api", "orders.manage" },
            AccessTokenLifetime = 900
        },

        new Client
        {
            ClientId = "internal.api.consumer",
            ClientName = "Internal API Consumer",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret(Required(config, "ClientSecrets:InternalService").Sha256()) },
            AllowedScopes = { "internal-api" },
            AccessTokenType = AccessTokenType.Jwt,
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
            RefreshTokenExpiration = TokenExpiration.Sliding,
            SlidingRefreshTokenLifetime = 604800,      // 7 days
            AbsoluteRefreshTokenLifetime = 2592000,    // 30 days
            AccessTokenLifetime = 300
        }
    });

builder.Services.AddRazorPages();

var app = builder.Build();

app.UseForwardedHeaders();
if (!app.Environment.IsDevelopment())
{
    app.UseHsts();
}
app.UseHttpsRedirection();

// Security headers for the UI
app.Use(async (ctx, next) =>
{
    ctx.Response.OnStarting(() =>
    {
        var h = ctx.Response.Headers;
        h["X-Content-Type-Options"] = "nosniff";
        h["Referrer-Policy"] = "no-referrer";
        if (!ctx.Request.Path.StartsWithSegments("/connect") && !h.ContainsKey("Content-Security-Policy"))
        {
            h["Content-Security-Policy"] =
                "default-src 'self'; object-src 'none'; base-uri 'self'; frame-ancestors 'none'; " +
                "form-action 'self' https://app.example.com https://spa.example.com; upgrade-insecure-requests";
            h["X-Frame-Options"] = "DENY";
        }
        return Task.CompletedTask;
    });
    await next();
});

app.UseRateLimiter();
app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();

app.MapRazorPages();

app.Run();
```

## Fixed `appsettings.json`

```json
{
  "Logging": { "LogLevel": { "Default": "Information", "Microsoft.AspNetCore": "Warning" } },
  "AllowedHosts": "identity.example.com",
  "IdentityServer": { "IssuerUri": "https://identity.example.com" },
  "ReverseProxy": { "ProxyAddress": "10.0.0.1" },
  "DataProtection": { "KeyPath": "/var/identity/dp-keys" },
  "ClientSecrets": {
    "WebApp": "",
    "BackgroundWorker": "",
    "InternalService": ""
  }
}
```

Supply the secrets through environment variables (`ClientSecrets__WebApp`), user-secrets, or Key Vault / AWS Secrets Manager. **Rotate every secret that was committed.** Assume they are compromised.

## csproj

Keep `Duende.IdentityServer` on the latest 8.0.x patch. Remove `Microsoft.AspNetCore.Authentication.Google` if it isn't wired up. Add `Duende.IdentityServer.EntityFramework` for the persisted operational store: grants, sessions and keys.

## Summary of changes

1. **Keys.** The developer credential is replaced by automatic key management: ES256 primary, RS256 fallback, 90/14/14 days.
2. **Secrets.** Every client secret comes from configuration and fails fast if missing. Plaintext values are removed from `appsettings.json`.
3. **Flows.** Implicit is replaced by Code + PKCE. `web.app` uses the Code flow only, with PKCE required.
4. **Redirects.** Wildcards are replaced by exact URIs.
5. **Token lifetimes.** Access tokens are short (5 to 15 minutes). Refresh tokens are one-time use with bounded lifetimes. Client lifetimes are tied to the user session.
6. **Transport.** Forwarded headers trust only 10.0.0.1. HSTS, HTTPS redirection and a pinned issuer are added.
7. **Data Protection.** A shared, persisted key ring with an application name.
8. **Headers.** CSP, frame-ancestors, nosniff and referrer policy.
9. **Rate limiting.** On the token, authorize and login endpoints.
10. **Auditing.** All IdentityServer event categories are enabled. Forward them to a SIEM through an `IEventSink`.
11. **Sessions.** Server-side sessions, an 8 hour absolute cookie, expired-session cleanup and back-channel logout.
12. **Hosting.** `AllowedHosts` restricted.

## Still to do (operational)

- Move clients and resources to a database (the EF configuration store). Move grants, sessions and keys to a persisted operational store.
- Consider `private_key_jwt` or mTLS for M2M clients, plus DPoP or PAR for `web.app`.
- Add account lockout and MFA to the login UI. Make the login page's error messages generic.
- Set up dependency scanning and patch management, and run regular penetration tests.
