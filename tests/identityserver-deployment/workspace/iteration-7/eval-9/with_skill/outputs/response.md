# Rate limiting IdentityServer protocol endpoints

## Why `RequireRateLimiting` on /connect/token never fires
IdentityServer has **no built-in rate limiting**. It also matches its protocol endpoints (`/connect/token`, `/connect/authorize`, and so on) with its **own middleware**, not with ASP.NET Core endpoint routing. Those requests never reach a routed endpoint, so endpoint metadata such as `RequireRateLimiting("policy")` doesn't apply. A `MapPost("/connect/token").RequireRateLimiting(...)` is never hit, because IdentityServer handles the request first.

**Only the GLOBAL limiter applies to protocol endpoints.** Named policies still work on your own routed pages (login, consent Razor Pages).

## Correct approach: a global limiter partitioned by path, registered before UseIdentityServer
```csharp
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.RateLimiting;

builder.Services.AddRateLimiter(options =>
{
    options.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(context =>
    {
        var ip = context.Connection.RemoteIpAddress?.ToString() ?? "unknown"; // needs ForwardedHeaders behind a proxy
        var path = context.Request.Path.Value?.ToLowerInvariant() ?? "";

        // approximate per-endpoint limits by partitioning on path
        if (path.StartsWith("/connect/token"))
            return RateLimitPartition.GetSlidingWindowLimiter($"token:{ip}", _ => new SlidingWindowRateLimiterOptions
            {
                PermitLimit = 20, Window = TimeSpan.FromMinutes(1), SegmentsPerWindow = 4
            });

        if (path.StartsWith("/connect/authorize"))
            return RateLimitPartition.GetSlidingWindowLimiter($"authorize:{ip}", _ => new SlidingWindowRateLimiterOptions
            {
                PermitLimit = 30, Window = TimeSpan.FromMinutes(1), SegmentsPerWindow = 4
            });

        return RateLimitPartition.GetNoLimiter("other");
    });

    // Token endpoint clients expect OAuth-style JSON, not an HTML 429
    options.OnRejected = async (ctx, ct) =>
    {
        ctx.HttpContext.Response.StatusCode = StatusCodes.Status429TooManyRequests;
        if (ctx.Lease.TryGetMetadata(MetadataName.RetryAfter, out var retryAfter))
            ctx.HttpContext.Response.Headers.RetryAfter = ((int)retryAfter.TotalSeconds).ToString();
        ctx.HttpContext.Response.ContentType = "application/json";
        await ctx.HttpContext.Response.WriteAsync(
            """{"error":"slow_down","error_description":"Too many requests"}""", ct);
    };

    // Named policy, usable on your own routed pages (login/consent)
    options.AddFixedWindowLimiter("login", o => { o.PermitLimit = 10; o.Window = TimeSpan.FromMinutes(1); });
});

var app = builder.Build();

app.UseForwardedHeaders();  // if behind a proxy, so RemoteIpAddress is the real client
app.UseRateLimiter();       // BEFORE UseIdentityServer
app.UseIdentityServer();
app.UseAuthorization();

app.MapRazorPages().RequireRateLimiting("login"); // works: these are routed endpoints
```

## Layered approach
1. **Network layer, the first line of defense:** Nginx `limit_req`, Cloudflare, Azure App Gateway, AWS API Gateway. Coarse (by IP or path), but it stops volumetric abuse before it reaches the app.
2. **ASP.NET Core global limiter**, as shown above.
3. **Identity-aware limits per client** with `ICustomTokenRequestValidator`. It runs after validation, so `ClientId` and the user are known:

```csharp
public class RateLimitingTokenRequestValidator(IClientRateLimiter limiter) : ICustomTokenRequestValidator
{
    public Task ValidateAsync(CustomTokenRequestValidationContext context, CancellationToken ct)
    {
        var clientId = context.Result.ValidatedRequest.ClientId;
        if (limiter.IsOverLimit(clientId))
        {
            context.Result.IsError = true;
            context.Result.Error = "rate_limited";
            context.Result.ErrorDescription = "Too many requests";
        }
        return Task.CompletedTask;
    }
}

builder.Services.AddIdentityServer()
    // ...
    .AddCustomTokenRequestValidator<RateLimitingTokenRequestValidator>();
```
This validator runs **after** client authentication, secret validation and the database lookups. It doesn't shed load early, so pair it with layer 1 or 2.

In a multi-instance deployment the in-memory limiters are per instance. Size the limits with that in mind, or enforce shared limits at the gateway.
