# Client configuration review

```csharp
new Client
{
    ClientId = "my-web-app",
    AllowedGrantTypes = GrantTypes.Code,
    ClientSecrets = { new Secret("super-secret-password") },
    RedirectUris = { "https://app.example.com/signin-oidc/" },
    AllowedScopes = { "profile", "email", "api1" },
    AllowOfflineAccess = false
}
```

## Issues

1. **Secret is not hashed.** `new Secret("super-secret-password")` stores the value as if it were already a SHA-256 hash. The default validator hashes the incoming secret and compares it, so authentication will **fail**. Must be `.Sha256()` (or store a pre-computed hash).
2. **Plaintext secret hardcoded in source.** Even hashed, a literal secret in code ends up in source control. Load the hash from configuration / Key Vault. It's also a weak, guessable value — use a high-entropy random secret (or better, `private_key_jwt`/mTLS).
3. **Trailing slash in redirect URI.** Redirect URIs are matched exactly. The ASP.NET Core OIDC handler sends `https://app.example.com/signin-oidc` (no slash) → `invalid_redirect_uri` / "Invalid redirect_uri" error.
4. **Missing `openid` scope.** It's an OpenID Connect sign-in; `openid` is mandatory (returns `sub`). Without it in `AllowedScopes` the authentication request fails.
5. **`AllowOfflineAccess = false`.** Refresh tokens require `AllowOfflineAccess = true` (and the client requesting `offline_access`); otherwise no refresh token is issued.
6. **No post-logout redirect / logout URIs** (improvement): without `PostLogoutRedirectUris` the user isn't returned to the app after sign-out; add `FrontChannelLogoutUri`/`BackChannelLogoutUri` for single logout.
7. **PKCE** is on by default (`RequirePkce = true`) — fine, state it explicitly so nobody disables it. Use constants (`IdentityServerConstants.StandardScopes.*`) to avoid typos.

## Fixed

```csharp
new Client
{
    ClientId = "my-web-app",
    ClientName = "My Web App",

    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,

    // SHA-256 hash (Base64) loaded from configuration / vault
    ClientSecrets = { new Secret(builder.Configuration["Clients:MyWebApp:SecretHash"]) },

    RedirectUris = { "https://app.example.com/signin-oidc" },
    PostLogoutRedirectUris = { "https://app.example.com/signout-callback-oidc" },
    FrontChannelLogoutUri = "https://app.example.com/signout-oidc",

    AllowOfflineAccess = true,
    RefreshTokenUsage = TokenUsage.OneTimeOnly,

    AllowedScopes =
    {
        IdentityServerConstants.StandardScopes.OpenId,
        IdentityServerConstants.StandardScopes.Profile,
        IdentityServerConstants.StandardScopes.Email,
        "api1"
    }
}
```

## Registration it depends on

```csharp
builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(new IdentityResource[]
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile(),
        new IdentityResources.Email()
    })
    .AddInMemoryApiScopes(new[] { new ApiScope("api1") })
    .AddInMemoryClients(Config.Clients);

// ...
app.UseIdentityServer();
app.UseAuthorization();
```

Client side, request `openid profile email api1 offline_access` and set `SaveTokens = true`.
