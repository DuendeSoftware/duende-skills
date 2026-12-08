# Why your route `Cookie` transform is ignored

Since the security patch releases (2.2.1, 2.3.1, 3.0.1, 3.1.1, 4.0.4, 4.1.3, 4.2.1, 4.3.1) the BFF strips the `Cookie` header from **all** YARP requests (`RemoveCookieHeaderFromYarpRequests`, default `true`). This removal runs **after** YARP copies the request headers **and after the route's own transforms**, so a route-level transform that sets `Cookie` (e.g. `RequestHeader` transform in config, or `WithTransformRequestHeader`) is wiped out.

## Fix

Register a transform **after** `AddBffExtensions()` — transforms added later on the returned `IReverseProxyBuilder` run after the BFF removal and may intentionally set a specific cookie:

```csharp
builder.Services.AddReverseProxy()
    .LoadFromMemory(routes, clusters)   // or LoadFromConfig(...)
    .AddBffExtensions()
    .AddTransforms(ctx =>
    {
        if (ctx.Route.RouteId == "legacy-api")
        {
            ctx.AddRequestTransform(t =>
            {
                t.ProxyRequest.Headers.Remove("Cookie");
                t.ProxyRequest.Headers.Add("Cookie", "api-key=abc123");
                return ValueTask.CompletedTask;
            });
        }
    });
```

Set only the specific cookie the API needs — never copy the browser's cookies (that would leak the BFF session cookie). Better still, authenticate the API with the access token (`.WithAccessToken(...)`).

Alternative (not recommended): `options.RemoveCookieHeaderFromYarpRequests = false` in `AddBff(...)`, then explicitly remove `Cookie` (`RequestHeaderRemove`) on every other route.
