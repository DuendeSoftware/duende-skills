# Opting out of BFF's 401/403 conversion

When you mark an endpoint with `.AsBffApiEndpoint()`, BFF changes how challenges and forbids are handled. Instead of sending a 302 redirect to the IdP, it returns a plain `401` or `403`, which suits a SPA's `fetch` calls.

To get a real OIDC redirect on one endpoint, add `.SkipResponseHandling()`. You can also put the `[BffApiSkipResponseHandling]` attribute on a controller or action. This keeps the BFF anti-forgery check and only turns off the response conversion:

```csharp
app.MapGet("/api/secure-download", (HttpContext ctx) => Results.Ok("file"))
   .RequireAuthorization()
   .AsBffApiEndpoint()
   .SkipResponseHandling();   // the challenge becomes a 302 redirect to the IdP
```

The same thing on an MVC controller:

```csharp
[Route("api/report")]
[BffApi]
[BffApiSkipResponseHandling]
[Authorize]
public class ReportController : ControllerBase { ... }
```

## Other options
- **Leave the endpoint unmarked:** don't call `AsBffApiEndpoint()` at all. That also turns off the anti-forgery protection, so don't do it for endpoints that change state.
- **Trigger the challenge yourself:**

  ```csharp
  return Results.Challenge(new AuthenticationProperties { RedirectUri = "/api/secure-download" });
  ```

  BFF still converts this unless response handling is skipped.

## Caveat
Browsers can't follow a cross-origin OIDC redirect from a `fetch`/XHR call. Use this only for top-level navigations, such as links, downloads, or `window.location`.
