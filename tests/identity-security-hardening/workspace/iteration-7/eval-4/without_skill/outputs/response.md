# CSP headers and rate limiting

## Content Security Policy for the UI

Apply a strict CSP, plus related headers, to the Razor Pages UI (login, consent, logout, errors). Use a per-request nonce so inline scripts must be explicitly allowed. `frame-ancestors 'none'` and `X-Frame-Options: DENY` stop clickjacking.

Don't apply this CSP to protocol endpoints that render HTML meant to be framed or auto-posted. IdentityServer sets its own CSP on those, for example `form_post` responses and the check-session / front-channel logout iframes. The middleware below therefore skips responses that already have a CSP header, and skips `/connect/*`.

```csharp
// SecurityHeadersMiddleware.cs
using System.Security.Cryptography;

public sealed class SecurityHeadersMiddleware(RequestDelegate next)
{
    public async Task InvokeAsync(HttpContext context)
    {
        var nonce = Convert.ToBase64String(RandomNumberGenerator.GetBytes(16));
        context.Items["csp-nonce"] = nonce;

        context.Response.OnStarting(() =>
        {
            var path = context.Request.Path;
            var headers = context.Response.Headers;
            var isProtocolEndpoint = path.StartsWithSegments("/connect") ||
                                     path.StartsWithSegments("/.well-known");

            if (!isProtocolEndpoint && !headers.ContainsKey("Content-Security-Policy") &&
                (context.Response.ContentType?.StartsWith("text/html") ?? false))
            {
                headers["Content-Security-Policy"] =
                    "default-src 'self'; " +
                    $"script-src 'self' 'nonce-{nonce}'; " +
                    "style-src 'self'; " +
                    "img-src 'self' data:; " +
                    "font-src 'self'; " +
                    "connect-src 'self'; " +
                    "object-src 'none'; " +
                    "base-uri 'self'; " +
                    "form-action 'self' https://*.example.com; " + // see note below
                    "frame-ancestors 'none'; " +
                    "upgrade-insecure-requests";

                headers["X-Frame-Options"] = "DENY";
            }

            headers["X-Content-Type-Options"] = "nosniff";
            headers["Referrer-Policy"] = "no-referrer";
            headers["Permissions-Policy"] = "camera=(), microphone=(), geolocation=()";
            headers["Cross-Origin-Opener-Policy"] = "same-origin";
            return Task.CompletedTask;
        });

        await next(context);
    }
}
```

In Razor: `<script nonce="@Context.Items["csp-nonce"]" src="~/js/signin-redirect.js"></script>`.

**About `form-action`.** After login and consent, the browser redirects to the client's `redirect_uri`. With `response_mode=form_post`, it posts there. Chrome applies `form-action` to redirects that follow a form submission, so list your client origins explicitly. Use exact origins in production, not a wildcard. Otherwise logins break.

## Rate limiting (ASP.NET Core built-in)

```csharp
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.RateLimiting;

builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.OnRejected = (ctx, _) =>
    {
        if (ctx.Lease.TryGetMetadata(MetadataName.RetryAfter, out var retryAfter))
            ctx.HttpContext.Response.Headers.RetryAfter = ((int)retryAfter.TotalSeconds).ToString();
        return ValueTask.CompletedTask;
    };

    options.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(ctx =>
    {
        var ip = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";
        var path = ctx.Request.Path;

        if (path.StartsWithSegments("/connect/token"))
        {
            return RateLimitPartition.GetSlidingWindowLimiter("token:" + ip, _ => new SlidingWindowRateLimiterOptions
            {
                PermitLimit = 20,
                Window = TimeSpan.FromMinutes(1),
                SegmentsPerWindow = 6,          // 10-second segments
                QueueLimit = 0,
                QueueProcessingOrder = QueueProcessingOrder.OldestFirst
            });
        }

        if (path.StartsWithSegments("/connect/authorize"))
        {
            return RateLimitPartition.GetSlidingWindowLimiter("authorize:" + ip, _ => new SlidingWindowRateLimiterOptions
            {
                PermitLimit = 10,
                Window = TimeSpan.FromMinutes(1),
                SegmentsPerWindow = 6,
                QueueLimit = 0
            });
        }

        return RateLimitPartition.GetNoLimiter("none");
    });
});
```

A **global** limiter with path partitioning is used because IdentityServer's endpoints are served by `UseIdentityServer()` middleware, not endpoint routing. `[EnableRateLimiting]` and `RequireRateLimiting()` policies would never apply to them.

## Pipeline

```csharp
var app = builder.Build();

app.UseForwardedHeaders();             // if behind a proxy, so RemoteIpAddress is the real client IP
app.UseHsts();
app.UseHttpsRedirection();

app.UseMiddleware<SecurityHeadersMiddleware>();
app.UseRateLimiter();                  // before IdentityServer so requests are rejected early

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();

app.MapRazorPages();
app.Run();
```

## Things to watch

- **Behind a proxy or load balancer**, every request comes from the proxy IP unless forwarded headers are configured. Then all users share one bucket. Configure `ForwardedHeadersOptions` with `KnownProxies` and/or `KnownNetworks`.
- **Several instances.** The built-in limiter keeps counts in memory per node, so the effective limit is N × the limit. For strict global limits, use a Redis-backed limiter or enforce at the edge (WAF, API gateway, ALB/WAF rate rules).
- **NAT and corporate egress.** Many users can share one IP. 10 authorize requests per minute is tight for a whole office. Monitor 429s, and consider partitioning by `client_id` too, or using a higher limit.
- **Token endpoint.** M2M clients with a bad token cache can hit 20 per minute legitimately. Fix the caching (`Duende.AccessTokenManagement`) rather than raising the limit.
- **Brute-force login protection** belongs on the login page POST as well, together with account lockout in ASP.NET Identity. Rate limiting `/connect/authorize` does not cover `/Account/Login`.
- Test the CSP first with `Content-Security-Policy-Report-Only` and a `report-to` endpoint, then enforce it.
