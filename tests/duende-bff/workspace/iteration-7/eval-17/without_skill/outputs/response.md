# Why your Cookie header transform is ignored

BFF adds its own transforms to every YARP route through `AddBffExtensions()` / the default BFF transform provider. One of them **removes the `Cookie` header** from the request it forwards. The browser's cookies include the BFF session/auth cookie, and they must never reach downstream APIs. Remote APIs are supposed to authenticate with the bearer access token that BFF attaches.

Transforms run in order, and the BFF transform runs after (or replaces) the route-level transforms. So:

1. YARP applies `RequestHeader: Cookie = ...` from your route config.
2. BFF's transform removes all `Cookie` headers, including the one you just set.
3. The upstream API receives no cookie.

Recent BFF versions also tightened this behavior, so it's deliberate and not a bug.

## What to do
- **Preferred:** don't use cookies to authenticate to the API. Use `.WithAccessToken(RequiredTokenType.User/Client)` and have the API accept JWTs.
- **If the API truly needs a cookie:** register a custom transform that runs **after** BFF's transforms, either by plugging into BFF's transform customization or with a YARP `ITransformProvider` registered after BFF:

  ```csharp
  builder.Services.AddReverseProxy()
      .AddBffExtensions()
      .AddTransforms(ctx =>
      {
          if (ctx.Route.RouteId != "legacy-api") return;
          ctx.AddRequestTransform(t =>
          {
              t.ProxyRequest.Headers.Remove("Cookie");
              t.ProxyRequest.Headers.Add("Cookie", "legacy=value");
              return ValueTask.CompletedTask;
          });
      })
      .LoadFromMemory(routes, clusters);
  ```

  Then check that it actually arrives, because ordering depends on how the BFF version you use registers its transforms. Some versions give you a hook to override the default BFF transform builder instead.
- Avoid a header named `Cookie` for custom data. A dedicated header such as `X-Legacy-Session` is simpler and isn't stripped.
