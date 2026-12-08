# Why your route's `Cookie` transform is ignored

Since the security patch releases (2.2.1, 2.3.1, 3.0.1, 3.1.1, 4.0.4, 4.1.3, 4.2.1, 4.3.1), BFF **removes the `Cookie` request header on every YARP route** (`BffOptions.RemoveCookieHeaderFromYarpRequests`, default `true`). This keeps the BFF session cookie from leaking to downstream APIs.

The removal runs **after** YARP copies the request headers **and after the route's own transforms**. So a per-route transform such as `RequestHeader: Cookie` / `.WithTransformRequestHeader("Cookie", ...)` runs first and is then wiped out. That's why it looks ignored.

## Fix: set the cookie in a transform registered after `AddBffExtensions`
Transforms added through `.AddTransforms(...)` on the `IReverseProxyBuilder` that `AddBffExtensions()` returns run later, so they can intentionally set a specific cookie:

```csharp
builder.Services.AddReverseProxy()
    .AddBffExtensions()
    .LoadFromMemory(routes, clusters)
    .AddTransforms(builderContext =>
    {
        if (builderContext.Route.RouteId == "legacy-api")
        {
            builderContext.AddRequestTransform(ctx =>
            {
                ctx.ProxyRequest.Headers.Remove("Cookie");
                ctx.ProxyRequest.Headers.TryAddWithoutValidation("Cookie", "api-key-cookie=value");
                return ValueTask.CompletedTask;
            });
        }
    });
```

Set only the cookie that API needs. **Don't copy the browser's cookies back**, because that reintroduces the session-cookie leak.

## Alternative (not recommended)

```csharp
builder.Services.AddBff(options =>
{
    // WARNING: forwards the BFF session cookie to every API proxied through YARP
    options.RemoveCookieHeaderFromYarpRequests = false;
});
```

If you turn it off, add `.WithTransformRequestHeaderRemove("Cookie")` (or `{ "RequestHeaderRemove": "Cookie" }`) to every route that doesn't need cookies. `BffOptions` is in `Duende.Bff.Configuration` in 4.x.

Better still, have the API authenticate with the access token BFF attaches (`.WithAccessToken(TokenType.User)`) instead of cookies.
