# Migrating to BFF v4

What changes:
- `AddCookie` and `AddOpenIdConnect` move to `AddBff().ConfigureCookies()` and `.ConfigureOpenIdConnect()`. BFF sets up the schemes and the default scheme options.
- Remove `MapBffManagementEndpoints()`. v4 registers the management endpoints automatically.
- `.RequireAccessToken(TokenType.User)` becomes `.WithAccessToken(RequiredTokenType.User)`.
- Remote APIs need `.AddRemoteApis()` (package `Duende.BFF.Yarp`).
- v4 already uses `__Host-` cookie names and secure defaults, so you don't need to set the cookie name yourself.

```csharp
using Duende.Bff;
using Duende.Bff.AccessTokenManagement;
using Duende.Bff.Yarp;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = "https://identity.example.com";
        options.ClientId = "spa";
        options.ClientSecret = "secret";
        options.ResponseType = "code";
        options.ResponseMode = "query";
        options.SaveTokens = true;
        options.MapInboundClaims = false;
        options.GetClaimsFromUserInfoEndpoint = true;

        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("api1");
        options.Scope.Add("offline_access"); // needed for refresh; was missing in v3 code
    })
    .ConfigureCookies(options =>
    {
        options.Cookie.SameSite = SameSiteMode.Strict; // keep Strict only if the IDP is same-site; otherwise Lax
    })
    .AddRemoteApis();

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

// MapBffManagementEndpoints() removed: automatic in v4

app.MapRemoteBffApiEndpoint("/api/data", new Uri("https://api.example.com"))
    .WithAccessToken(RequiredTokenType.User);

app.Run();
```

Other v4 changes to keep in mind:
- `TokenType.OptionalUserToken` becomes `RequiredTokenType.UserOrNone`.
- `EnableSessionCleanup` is gone. Use `.AddSessionCleanupBackgroundProcess()`.
- Custom token retrievers implement `IAccessTokenRetriever` directly, because `DefaultAccessTokenRetriever` is now internal.
- Session store APIs use `UserSessionKey` and `PartitionKey`.
- I added an explicit `UseRouting()`. `UseBff()` must sit between routing and authorization.
