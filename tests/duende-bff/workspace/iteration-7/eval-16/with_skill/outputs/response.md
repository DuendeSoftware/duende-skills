# Duende.BFF 4.3.1: Cookie header stripped on YARP routes, and 401s on frontend remote APIs

There are two separate **security fixes** in this patch line: 2.2.1, 2.3.1, 3.0.1, 3.1.1, 4.0.4, 4.1.3, 4.2.1 and 4.3.1.

## 1. The browser's `Cookie` header is removed on YARP routes
`MapRemoteBffApiEndpoint` always stripped `Cookie`. Now **every YARP route** does too, with or without token metadata, through both `AddYarpConfig` and `AddReverseProxy().AddBffExtensions()`. The BFF session cookie must never leave the BFF. The removal happens after YARP copies headers and after the route's own transforms run.

**Recommended:** stop relying on cookies downstream. Have the API authenticate with the access token BFF attaches:

```csharp
new RouteConfig { RouteId = "api", ClusterId = "api", Match = new() { Path = "/api/{**catch-all}" } }
    .WithAccessToken(TokenType.User)
    .WithAntiforgeryCheck();
```

**If the API needs a specific non-session cookie**, add it in a transform registered *after* `AddBffExtensions`, which runs after the removal. Set only what's needed and never copy the browser's cookies back:

```csharp
builder.Services.AddReverseProxy()
    .AddBffExtensions()
    .LoadFromMemory(routes, clusters)
    .AddTransforms(ctx =>
    {
        if (ctx.Route.RouteId == "legacy-api")
        {
            ctx.AddRequestTransform(t =>
            {
                t.ProxyRequest.Headers.Remove("Cookie");
                t.ProxyRequest.Headers.Add("Cookie", "tenant=acme");
                return ValueTask.CompletedTask;
            });
        }
    });
```

**Opt out (not recommended):**

```csharp
builder.Services.AddBff(options =>
{
    // WARNING: forwards the BFF session cookie to every API proxied through YARP
    options.RemoveCookieHeaderFromYarpRequests = false;
});
```

If you do opt out, still remove the cookie on every route that doesn't need it: `.WithTransformRequestHeaderRemove("Cookie")`, or `{ "RequestHeaderRemove": "Cookie" }` in JSON.

## 2. Frontend remote APIs now require `X-CSRF: 1`
For multi-frontend remote APIs (`AddRemoteApi` / `WithRemoteApis` / `Frontends:<name>:RemoteApis`), BFF now checks the anti-forgery header and returns **401** (logging a warning) *before* attaching a token. Earlier 4.x versions forwarded these requests without checking. That explains the 401s. Fix it in the SPA:

```javascript
fetch('/api/orders', { headers: { 'X-CSRF': '1' } });
```

There's no per-API opt-out. If you really need one, use the `BffOptions.DisableAntiForgeryCheck` delegate (the header name and value come from `AntiForgeryHeaderName` and `AntiForgeryHeaderValue`).

## Checklist
1. Add `X-CSRF: 1` to all SPA API calls, ideally in one fetch wrapper.
2. Make downstream APIs accept the bearer token instead of cookies.
3. Add specific cookies only through late transforms. Leave `RemoveCookieHeaderFromYarpRequests` at `true`.
