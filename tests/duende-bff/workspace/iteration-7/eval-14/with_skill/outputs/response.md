# Bypassing BFF's 401/403 handling: `.SkipResponseHandling()`

`.AsBffApiEndpoint()` (and `[BffApi]`) makes BFF convert authentication challenges and forbids into plain **401/403** responses, instead of the 302 redirect to the IDP. That's right for `fetch()` calls. To get the normal ASP.NET Core behavior, where an unauthenticated request is challenged and redirected to the OIDC provider, add **`.SkipResponseHandling()`** (new in v4):

```csharp
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = "https://idp.example.com";
        options.ClientId = "spa-bff-client";
        options.ClientSecret = "secret";
        options.ResponseType = "code";
        options.ResponseMode = "query";
        options.SaveTokens = true;
        options.MapInboundClaims = false;
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access");
    });

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.MapGet("/api/interactive", () => Results.Ok("data"))
    .RequireAuthorization()
    .AsBffApiEndpoint()        // still enforces X-CSRF anti-forgery
    .SkipResponseHandling();   // challenge → real 302 to the IDP

app.Run();
```

Things to keep in mind:
- Anti-forgery still applies, so the request needs `X-CSRF: 1`. A plain browser navigation can't send that header. If the endpoint is meant to be opened with a top-level navigation, you'd also need `.SkipAntiforgery()`. Only do that for safe GET endpoints with no side effects.
- `fetch()` can't usefully follow a cross-origin redirect to the IDP: it ends in a CORS or opaque-response failure. Usually the better approach is to keep the 401 and have the SPA navigate to `/bff/login?returnUrl=...`.
- For MVC, apply the equivalent per controller or endpoint, or call `SkipResponseHandling()` on the mapped convention.
