# Migrating from BFF v3 to v4

## What changes
1. **Authentication setup:** BFF v4 can own it. Replace `AddAuthentication().AddCookie().AddOpenIdConnect()` with `AddBff().ConfigureOpenIdConnect(...).ConfigureCookies(...)`. BFF sets the default, challenge and sign-out schemes, and adds the recommended defaults: `SaveTokens`, the `__Host-` cookie, SameSite, and so on.
2. **Management endpoints:** `MapBffManagementEndpoints()` isn't needed anymore. They're mapped automatically. Remove the call to avoid duplicate routes. If you want to map them yourself, turn the automatic mapping off with `AutomaticallyRegisterBffMiddleware`/`DisableAutomaticManagementEndpointMapping` in `BffOptions`.
3. **Token requirement:** `.RequireAccessToken(TokenType.User)` becomes `.WithAccessToken(RequiredTokenType.User)`. The `TokenType` enum is renamed to `RequiredTokenType`.
4. **Remote APIs:** remote API support needs `Duende.BFF.Yarp` and `.AddRemoteApis()`.
5. **Middleware:** `UseRouting()` should come before `UseAuthentication`/`UseBff`.

## v4 code

```csharp
using Duende.Bff;
using Duende.Bff.Yarp;
using Duende.Bff.AccessTokenManagement;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = "https://identity.example.com";
        options.ClientId = "spa";
        options.ClientSecret = "secret";
        options.ResponseType = "code";
        options.ResponseMode = "query";
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("api1");
        options.Scope.Add("offline_access");   // recommended so BFF can refresh tokens
        options.SaveTokens = true;
        options.GetClaimsFromUserInfoEndpoint = true;
        options.MapInboundClaims = false;
    })
    .ConfigureCookies(options =>
    {
        options.Cookie.Name = "__Host-bff";
        options.Cookie.SameSite = SameSiteMode.Strict;
    })
    .AddRemoteApis();

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

// MapBffManagementEndpoints() removed: management endpoints are mapped automatically in v4

app.MapRemoteBffApiEndpoint("/api/data", new Uri("https://api.example.com"))
   .WithAccessToken(RequiredTokenType.User);

app.Run();
```

## Other v3 → v4 items to check
- **Session store:** `AddServerSideSessions()` and the EF store work the same way. The schema may need a migration, because v4 adds partitioning for multiple frontends.
- **Custom token retrievers:** implement `IAccessTokenRetriever` directly. `DefaultAccessTokenRetriever` can no longer be inherited.
- **Packages:** reference `Duende.BFF.Yarp` explicitly, and update `Duende.AccessTokenManagement` usages to v3 (`TokenResult<T>`, `WasSuccessful`).
- **Login URL:** `/bff/login?returnUrl=...` is unchanged, so the SPA needs no changes, and it still has to send `X-CSRF: 1`.
