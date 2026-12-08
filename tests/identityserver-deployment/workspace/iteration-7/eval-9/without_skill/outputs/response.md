# Rate limiting IdentityServer protocol endpoints

## Why `RequireRateLimiting` never triggers
IdentityServer's protocol endpoints (`/connect/token`, `/connect/authorize`, …) are not ASP.NET Core endpoint-routed endpoints; they're handled by IdentityServer's middleware (`UseIdentityServer()`), which short-circuits the request. There is no `Endpoint` to attach metadata to, so `.RequireRateLimiting("policy")` or `[EnableRateLimiting]` on something you mapped yourself is never consulted (and a `MapPost("/connect/token")` would never even be reached). The rate limiter only applies named policies based on endpoint metadata.

## Correct approach: global limiter partitioned by path
Use `GlobalLimiter`, and put `UseRateLimiter()` **before** `UseIdentityServer()`.

```csharp
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.RateLimiting;

builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;

    options.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(ctx =>
    {
        var path = ctx.Request.Path;
        var ip = ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown";

        if (path.StartsWithSegments("/connect/token"))
        {
            // Partition by client_id would be nicer, but reading the form here is costly;
            // per-IP is a reasonable first line of defence.
            return RateLimitPartition.GetFixedWindowLimiter("token:" + ip, _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 30,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0
            });
        }

        if (path.StartsWithSegments("/connect/authorize"))
        {
            return RateLimitPartition.GetSlidingWindowLimiter("authz:" + ip, _ => new SlidingWindowRateLimiterOptions
            {
                PermitLimit = 60,
                Window = TimeSpan.FromMinutes(1),
                SegmentsPerWindow = 6,
                QueueLimit = 0
            });
        }

        return RateLimitPartition.GetNoLimiter("none");
    });

    options.OnRejected = (ctx, _) =>
    {
        ctx.HttpContext.Response.Headers.RetryAfter = "60";
        return ValueTask.CompletedTask;
    };
});

var app = builder.Build();

app.UseForwardedHeaders();  // if behind a proxy, so RemoteIpAddress is the real client
app.UseRateLimiter();       // must run before IdentityServer
app.UseIdentityServer();
```

Notes:
- Behind a proxy, without forwarded headers all clients share the proxy's IP and get limited together.
- Token endpoint 429s should be OAuth-friendly; clients typically retry on 429 with `Retry-After`.
- Consider edge rate limiting (WAF/Nginx/Cloudflare) too; in-process limits are per instance, so with N replicas the effective limit is N× unless you use a distributed limiter.
- Brute force against user passwords is better handled in your login page (lockout via ASP.NET Identity).
