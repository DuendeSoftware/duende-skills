# Duende.BFF 4.3.1: Cookie header no longer forwarded on YARP routes

**What changed:** 4.3.1 (and 2.2.1, 2.3.1, 3.0.1, 3.1.1, 4.0.4, 4.1.3, 4.2.1) is a security fix: the BFF now **removes the browser's `Cookie` header from every YARP-proxied request** (with or without token metadata, `AddReverseProxy().AddBffExtensions()` and frontend config), like `MapRemoteBffApiEndpoint` always did. Otherwise the BFF session cookie leaks to downstream APIs. Controlled by `BffOptions.RemoveCookieHeaderFromYarpRequests` (default `true`).

Separately, those same releases enforce the **anti-forgery header on a frontend's remote APIs** (`AddRemoteApi`/`WithRemoteApis`/`Frontends:<name>:RemoteApis`): requests without `X-CSRF: 1` now get **401** (and a log warning) before a token is attached. That explains the 401s on your frontend remote API calls.

## Recommended handling

1. **Authenticate the API with the access token, not cookies**:
```csharp
new RouteConfig { RouteId = "api", ClusterId = "api", Match = new() { Path = "/api/{**catch-all}" } }
    .WithAccessToken(RequiredTokenType.User)
    .WithAntiforgeryCheck();
```
and make the API validate bearer JWTs.

2. **Send `X-CSRF: 1` from the SPA** on all remote API calls:
```javascript
fetch('/api/data', { headers: { 'X-CSRF': '1' } });
```
(Header name/value from `AntiForgeryHeaderName`/`AntiForgeryHeaderValue`. If a specific route truly can't send it, use the `DisableAntiForgeryCheck` delegate — there's no per-API skip.)

3. If one API needs a *specific* cookie (not the browser's), add a transform **after** `AddBffExtensions`:
```csharp
builder.Services.AddReverseProxy()
    .AddBffExtensions()
    .AddTransforms(ctx =>
    {
        if (ctx.Route.RouteId == "legacy")
            ctx.AddRequestTransform(t =>
            {
                t.ProxyRequest.Headers.Add("Cookie", "legacy-key=...");
                return ValueTask.CompletedTask;
            });
    });
```
Don't copy the browser cookies back.

4. **Opt-out (not recommended):**
```csharp
builder.Services.AddBff(options => options.RemoveCookieHeaderFromYarpRequests = false);
```
This forwards the BFF session cookie to every proxied API; if you do, remove `Cookie` per route that doesn't need it (`.WithTransformRequestHeaderRemove("Cookie")` / `{ "RequestHeaderRemove": "Cookie" }`).
