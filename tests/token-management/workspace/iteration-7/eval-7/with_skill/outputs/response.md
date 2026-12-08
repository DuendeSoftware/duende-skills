# Review: problems found

### 1. `SaveTokens = true` is missing
`AddOpenIdConnectAccessTokenManagement` reads tokens from the auth session. Without `SaveTokens`, no tokens are stored, so user token retrieval fails at runtime.

### 2. The `offline_access` scope is missing
No refresh token is issued. When the access token expires, the user has to sign in again.

### 3. Refresh tokens aren't revoked on sign-out
The cookie has no `OnSigningOut` handler calling `e.HttpContext.RevokeRefreshTokenAsync()`, so refresh tokens stay valid after logout.

### 4. The default schemes are missing
`AddAuthentication()` sets no `DefaultScheme = "cookie"` or `DefaultChallengeScheme = "oidc"`. Sign-in and challenge won't work as intended.

### 5. `"catalog.client"` is never defined
`AddClientCredentialsTokenHandler("catalog.client")` refers to a client that was never registered with `AddClientCredentialsTokenManagement().AddClient(...)`. Token requests fail. In v4 the name is also strongly typed: `ClientCredentialsClientName.Parse("catalog.client")`.

Alternatively, if you meant to use the OIDC client's own credentials, use `.AddClientAccessTokenHandler()`.

### 6. No resiliency handler
When you use `AddClientCredentialsTokenHandler` directly, nothing retries a 401 caused by an expired token or a DPoP nonce challenge. Add `.AddDefaultAccessTokenResiliency()`, or use `AddClientCredentialsHttpClient`, which includes it.

### 7. The token is cached manually in a field
`_cachedToken` is never invalidated, so the app keeps sending an expired token. It also bypasses the library's cache, buffer and refresh logic. If the service is a singleton, the token may be shared between users. Call `GetAccessTokenAsync` every time; the library serves it from cache. Better still, let the HTTP client handler attach it.

### 8. `.GetToken()` is called without checking `Succeeded`
`GetToken()` throws when the token request fails, and the real error is lost. Check `result.Succeeded` first.

### 9. Smaller issues
- `Scope` isn't cleared before adding scopes. Add `profile` as needed.
- Set `MapInboundClaims = false`.
- The client secret is hard-coded. Use secrets or Key Vault, or `private_key_jwt`.
- No `CancellationToken` is passed.

## Corrected version

```csharp
builder.Services.AddAuthentication(o =>
    {
        o.DefaultScheme = "cookie";
        o.DefaultChallengeScheme = "oidc";
    })
    .AddCookie("cookie", o =>
    {
        o.Events.OnSigningOut = async e => await e.HttpContext.RevokeRefreshTokenAsync();
    })
    .AddOpenIdConnect("oidc", options =>
    {
        options.Authority = "https://sts.example.com";
        options.ClientId = "webapp";
        options.ClientSecret = builder.Configuration["IdentityServer:ClientSecret"];
        options.ResponseType = "code";
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("api1");
        options.Scope.Add("offline_access");
        options.MapInboundClaims = false;
        options.SaveTokens = true;
    });

builder.Services.AddOpenIdConnectAccessTokenManagement();

builder.Services.AddClientCredentialsTokenManagement()
    .AddClient(ClientCredentialsClientName.Parse("catalog.client"), c =>
    {
        c.TokenEndpoint = new Uri("https://sts.example.com/connect/token");
        c.ClientId = ClientId.Parse("catalog-client");
        c.ClientSecret = ClientSecret.Parse(builder.Configuration["Catalog:ClientSecret"]!);
        c.Scope = Scope.Parse("catalog");
    });

builder.Services.AddHttpClient<ApiClient>(c => c.BaseAddress = new Uri("https://api.example.com"))
    .AddDefaultAccessTokenResiliency()
    .AddClientCredentialsTokenHandler(ClientCredentialsClientName.Parse("catalog.client"));
```

```csharp
// Service: no field cache
public async Task<string?> GetTokenAsync(CancellationToken ct)
{
    var result = await _tokenManager.GetAccessTokenAsync(
        ClientCredentialsClientName.Parse("catalog.client"), ct: ct);
    if (!result.Succeeded)
    {
        _logger.LogError("Failed to obtain access token");
        return null;
    }
    return result.GetToken().AccessToken.ToString();
}
```
