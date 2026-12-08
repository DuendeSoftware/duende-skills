# Review of `my-web-app`

## Problems
1. **Missing `openid` scope.** Without it, this is plain OAuth with no OIDC authentication, so no id_token is issued and users can't sign in. Add `"openid"`.
2. **`email` (and `profile`) need identity resources.** Make sure `IdentityResources.Email()` and `IdentityResources.Profile()` are registered, or the request fails with `invalid_scope`.
3. **Hardcoded, weak, unhashed secret.** `new Secret("super-secret-password")` stores the plain value (IdentityServer expects a hash), puts it in source control, and is guessable. Use `.Sha256()` on a strong random value loaded from configuration or a vault. Better still, use `private_key_jwt`.
4. **Trailing slash in the redirect URI.** Redirect URIs are matched exactly. The ASP.NET Core OIDC handler sends `https://app.example.com/signin-oidc` (no slash), so the request would fail.
5. **`AllowOfflineAccess = false`.** The app needs refresh tokens, so set it to `true` (the client then requests `offline_access`).
6. **PKCE.** It's on by default (`RequirePkce = true`) in current versions. State it explicitly and make sure the client uses it.
7. **No post-logout redirect or logout URIs.** Add `PostLogoutRedirectUris` and, ideally, `FrontChannelLogoutUri`/`BackChannelLogoutUri` for proper sign-out.
8. **`api1` must exist as an `ApiScope`**, or the request fails with `invalid_scope`.
9. Refresh token hardening (optional): use one-time refresh tokens with sliding lifetimes.

## Fixed configuration
```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

var clients = new[]
{
    new Client
    {
        ClientId = "my-web-app",
        ClientName = "My Web App",
        AllowedGrantTypes = GrantTypes.Code,
        RequirePkce = true,
        ClientSecrets = { new Secret(builder.Configuration["Clients:MyWebApp:Secret"]!.Sha256()) },

        RedirectUris = { "https://app.example.com/signin-oidc" },
        PostLogoutRedirectUris = { "https://app.example.com/signout-callback-oidc" },
        FrontChannelLogoutUri = "https://app.example.com/signout-oidc",

        AllowedScopes = { "openid", "profile", "email", "api1" },

        AllowOfflineAccess = true,
        RefreshTokenUsage = TokenUsage.OneTimeOnly,
        RefreshTokenExpiration = TokenExpiration.Sliding
    }
};

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(new IdentityResource[]
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile(),
        new IdentityResources.Email()
    })
    .AddInMemoryApiScopes(new[] { new ApiScope("api1", "API 1") })
    .AddInMemoryClients(clients);

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

On the client, request `openid profile email api1 offline_access` and set `SaveTokens = true` and `GetClaimsFromUserInfoEndpoint = true`.
