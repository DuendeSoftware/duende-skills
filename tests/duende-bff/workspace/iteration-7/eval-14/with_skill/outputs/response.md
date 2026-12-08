# Bypassing BFF's 401/403 conversion: `SkipResponseHandling()`

For `AsBffApiEndpoint()` endpoints, BFF turns authentication challenges/forbids into plain 401/403 responses (so `fetch` doesn't get a redirect to the IdP). In v4 opt out per endpoint with `.SkipResponseHandling()`; then the normal ASP.NET Core challenge happens — a 302 to the OIDC authorize endpoint.

```csharp
app.MapGet("/api/interactive", () => Results.Ok("data"))
    .RequireAuthorization()
    .AsBffApiEndpoint()
    .SkipResponseHandling();
```

MVC controllers: the equivalent attribute/metadata (`[BffApi]` plus skip-response-handling metadata, e.g. `[BffApiSkipResponseHandling]`).

Caveats:
- Anti-forgery (`X-CSRF`) is still enforced; only response handling is skipped. Use `.SkipAntiforgery()` separately if the endpoint is reached by top-level navigation.
- A redirect only makes sense for browser navigations; `fetch()` would follow the redirect cross-origin and fail with CORS. For SPA calls prefer the 401 and navigate to `/bff/login`.
