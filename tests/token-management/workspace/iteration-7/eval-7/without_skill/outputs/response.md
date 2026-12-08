# Review findings

1. **No default schemes** – `AddAuthentication()` has no `DefaultScheme = "cookie"` / `DefaultChallengeScheme = "oidc"`; token management can't find the user's session tokens.
2. **`SaveTokens` not set** – without `options.SaveTokens = true` no access/refresh tokens are stored in the cookie, so user token management has nothing to use.
3. **No `offline_access` scope** – no refresh token, so tokens can't be renewed and calls fail after expiry.
4. **Wrong handler / unregistered client** – `AddClientCredentialsTokenHandler("catalog.client")` but no `AddClientCredentialsTokenManagement().AddClient("catalog.client", ...)` exists. And if the API should be called on behalf of the user (scope `api1` requested on login), use `.AddUserAccessTokenHandler()`. Also in v4 the name should be `ClientCredentialsClientName.Parse("catalog.client")`.
5. **Hardcoded secret** – move `ClientSecret` to configuration/secret store.
6. **Manual caching in a field** – `_cachedToken` never expires, is never refreshed, may be shared across users (if service is singleton/typed client lifetime) → token leakage and 401s after expiry. The library already caches and refreshes; remove it.
7. **Not checking result** – `result.GetToken()` ignores failures; use `if (!result.WasSuccessful(out var token, out var failure))`.
8. **Returns the token** – `CallApi` returns the raw access token string; don't expose/log tokens.
9. **Manual retrieval at all** – prefer letting the HTTP handler attach the token instead of calling `GetAccessTokenAsync` yourself.
10. Consider `MapInboundClaims = false`, PKCE (default on), and revoking refresh token on sign-out (`HttpContext.RevokeRefreshTokenAsync()`).

Fixed:

```csharp
builder.Services.AddAuthentication(o =>
    {
        o.DefaultScheme = "cookie";
        o.DefaultChallengeScheme = "oidc";
    })
    .AddCookie("cookie")
    .AddOpenIdConnect("oidc", options =>
    {
        options.Authority = "https://sts.example.com";
        options.ClientId = "webapp";
        options.ClientSecret = builder.Configuration["IdentityServer:ClientSecret"];
        options.ResponseType = "code";
        options.Scope.Add("openid");
        options.Scope.Add("api1");
        options.Scope.Add("offline_access");
        options.SaveTokens = true;
    });

builder.Services.AddOpenIdConnectAccessTokenManagement();

builder.Services.AddHttpClient<ApiClient>(c => c.BaseAddress = new Uri("https://api.example.com"))
    .AddUserAccessTokenHandler();
```

```csharp
public class ApiClient(HttpClient http)
{
    public Task<string> CallApi(CancellationToken ct) => http.GetStringAsync("data", ct);
}
```
