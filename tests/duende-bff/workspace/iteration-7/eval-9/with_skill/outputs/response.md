# Migrating the V3 setup to V4

Changes:
- Remove `AddAuthentication().AddCookie().AddOpenIdConnect()` → use `AddBff().ConfigureOpenIdConnect(...).ConfigureCookies(...)`. BFF sets up the schemes and defaults (cookie name `__Host-bff`-style secure cookie, code flow etc.).
- Remove `app.MapBffManagementEndpoints()` – management endpoints are auto-registered in v4.
- `.RequireAccessToken(TokenType.User)` → `.WithAccessToken(RequiredTokenType.User)` (enum renamed; namespace `Duende.Bff.AccessTokenManagement`).
- Remote APIs: `.AddRemoteApis()` on the BFF builder (package `Duende.BFF.Yarp`).

```csharp
using Duende.Bff;
using Duende.Bff.AccessTokenManagement;
using Duende.Bff.Yarp;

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
        options.Scope.Add("offline_access");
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

// No MapBffManagementEndpoints() in v4
app.MapRemoteBffApiEndpoint("/api/data", new Uri("https://api.example.com"))
    .WithAccessToken(RequiredTokenType.User);

app.Run();
```

Other v4 changes to watch: `EnableSessionCleanup` → `.AddSessionCleanupBackgroundProcess()`; `DefaultAccessTokenRetriever` is internal (implement `IAccessTokenRetriever`); `OptionalUserToken` → `UserOrNone`; session store uses `UserSessionKey`/`PartitionKey`. Keep `SameSite=Strict` only if your IdP is same-site; otherwise `Lax`.
