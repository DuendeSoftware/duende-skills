# CSP headers and rate limiting for IdentityServer

## Key caveat about rate limiting
Duende IdentityServer has **no built-in rate limiting**, and its protocol endpoints (`/connect/token`, `/connect/authorize`) are handled by **IdentityServer's own middleware, not ASP.NET Core endpoint routing**. So `RequireRateLimiting("token")` / `[EnableRateLimiting]` will never run for them. The only thing that works is the **global limiter**, partitioned by request path and client IP. Register `UseRateLimiter()` **before** `UseIdentityServer()`.

Named policies still work on your own Razor Pages (login/consent), so I've added one for the login page too.

## Program.cs

```csharp
using System.Net;
using System.Threading.RateLimiting;
using Duende.IdentityServer;
using Duende.IdentityServer.Models;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.AspNetCore.RateLimiting;
using Serilog;

var builder = WebApplication.CreateBuilder(args);

builder.Host.UseSerilog((ctx, lc) => lc
    .WriteTo.Console()
    .ReadFrom.Configuration(ctx.Configuration));

// (If behind a proxy/LB) so RemoteIpAddress is the real client IP, not the proxy
builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
    // o.KnownProxies.Add(IPAddress.Parse("10.0.0.1"));  // trust only your proxy
});

builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;

    // GLOBAL limiter: the only limiter that applies to /connect/* protocol endpoints
    options.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(context =>
    {
        var ip = context.Connection.RemoteIpAddress?.ToString() ?? "unknown";
        var path = context.Request.Path.Value ?? "/";

        // Token endpoint: sliding window, 20 requests / minute / IP
        if (path.StartsWith("/connect/token", StringComparison.OrdinalIgnoreCase))
        {
            return RateLimitPartition.GetSlidingWindowLimiter($"token:{ip}", _ =>
                new SlidingWindowRateLimiterOptions
                {
                    PermitLimit = 20,
                    Window = TimeSpan.FromMinutes(1),
                    SegmentsPerWindow = 6,      // 10-second segments
                    QueueLimit = 0,
                    AutoReplenishment = true
                });
        }

        // Authorize endpoint: 10 requests / minute / IP (sliding as well, for smoothness)
        if (path.StartsWith("/connect/authorize", StringComparison.OrdinalIgnoreCase))
        {
            return RateLimitPartition.GetSlidingWindowLimiter($"authorize:{ip}", _ =>
                new SlidingWindowRateLimiterOptions
                {
                    PermitLimit = 10,
                    Window = TimeSpan.FromMinutes(1),
                    SegmentsPerWindow = 6,
                    QueueLimit = 0,
                    AutoReplenishment = true
                });
        }

        return RateLimitPartition.GetNoLimiter("unlimited");
    });

    // Named policy for OUR routed login page (credential stuffing defense)
    options.AddPolicy("login-page", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 10,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0
            }));

    // OAuth-friendly rejection: JSON error + Retry-After
    options.OnRejected = async (ctx, ct) =>
    {
        if (ctx.Lease.TryGetMetadata(MetadataName.RetryAfter, out var retryAfter))
        {
            ctx.HttpContext.Response.Headers.RetryAfter =
                ((int)retryAfter.TotalSeconds).ToString();
        }
        ctx.HttpContext.Response.ContentType = "application/json";
        await ctx.HttpContext.Response.WriteAsync(
            """{"error":"slow_down","error_description":"Too many requests"}""", ct);
    };
});

builder.Services.AddIdentityServer()
    .AddDeveloperSigningCredential()
    // ... resources, scopes and clients unchanged ...
    ;

builder.Services.AddRazorPages();

var app = builder.Build();

app.UseForwardedHeaders();

// --- Security headers / CSP for the IdentityServer UI ---
app.Use(async (context, next) =>
{
    var path = context.Request.Path.Value ?? string.Empty;
    var isUiPath =
        path.StartsWith("/account", StringComparison.OrdinalIgnoreCase) ||
        path.StartsWith("/consent", StringComparison.OrdinalIgnoreCase) ||
        path.StartsWith("/grants", StringComparison.OrdinalIgnoreCase) ||
        path.StartsWith("/diagnostics", StringComparison.OrdinalIgnoreCase) ||
        path.StartsWith("/home/error", StringComparison.OrdinalIgnoreCase) ||
        path == "/";

    if (isUiPath)
    {
        var headers = context.Response.Headers;
        headers.Append("Content-Security-Policy",
            "default-src 'self'; " +
            "script-src 'self'; " +           // no inline scripts → blocks most XSS
            "style-src 'self'; " +
            "img-src 'self' data:; " +
            "font-src 'self'; " +
            "connect-src 'self'; " +
            "frame-ancestors 'none'; " +      // clickjacking
            "form-action 'self'; " +          // forms can only post back to us
            "base-uri 'self'; " +
            "object-src 'none'; " +
            "upgrade-insecure-requests");
        headers.Append("X-Frame-Options", "DENY");           // legacy clickjacking defense
        headers.Append("X-Content-Type-Options", "nosniff");
        headers.Append("Referrer-Policy", "strict-origin-when-cross-origin"); // or "no-referrer"
        headers.Append("Permissions-Policy", "camera=(), microphone=(), geolocation=()");
    }

    await next();
});

app.UseStaticFiles();
app.UseRouting();

// MUST be before UseIdentityServer so the global limiter sees /connect/* requests
app.UseRateLimiter();

app.UseIdentityServer();
app.UseAuthorization();

app.MapRazorPages().RequireRateLimiting("login-page");

app.Run();
```

## Notes and gotchas
- **CSP and form_post / sign-out iframes.** Don't put a strict `default-src`/`frame-ancestors 'none'` on `/connect/*`. IdentityServer sends its own CSP on endpoint responses that need it (e.g. `form_post` response mode and the check-session/end-session iframe pages use hashes and nonces). The front-channel logout page (`/account/logout` that renders `<iframe>`s to clients) needs `frame-src` for the client origins, or switch to back-channel logout.
- **Inline scripts in the quickstart UI:** the Duende UI template mostly uses external `.js` files, but check your pages. Move inline `<script>`/`style=""` into files, or use `nonce-`/`sha256-` values; don't add `'unsafe-inline'`.
- **CDN assets:** if you load Bootstrap from a CDN, add that exact origin (with SRI); better, self-host.
- **Report first:** deploy as `Content-Security-Policy-Report-Only` with `report-to` for a few days to find breakage.
- **IP behind a proxy:** without ForwardedHeaders configured with trusted `KnownProxies`, every request shares the proxy's IP and one bucket, and you'd lock out everyone. Trust X-Forwarded-For only from known proxies.
- **Multiple instances:** ASP.NET Core rate limiters are in-memory, per instance. With N instances the real limit is about N×. For a hard global limit, also limit at the gateway/WAF (AWS WAF, Azure Front Door, NGINX `limit_req`), which also sheds load earlier.
- **Per-client limits:** for limits by `client_id`/user, add an `ICustomTokenRequestValidator` (v8 signature has a `CancellationToken`). It runs after client authentication, so keep the IP limiter in front of it.
- Legitimate traffic: 20/min/IP on the token endpoint can be tight for a NAT'd office or a busy M2M worker sharing an IP. Watch the 429 rate and adjust.
