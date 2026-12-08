# Mobile app refresh token configuration

```csharp
new Client
{
    ClientId = "mobile-app",
    ClientName = "Mobile App",
    RequireClientSecret = false,               // native apps are public clients
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    RedirectUris = { "com.example.mobile:/oauth/callback" },
    PostLogoutRedirectUris = { "com.example.mobile:/oauth/logout" },
    AllowedScopes = { "openid", "profile", "api" },

    // refresh tokens
    AllowOfflineAccess = true,                             // allow the offline_access scope
    RefreshTokenUsage = TokenUsage.OneTimeOnly,            // rotate on every use
    RefreshTokenExpiration = TokenExpiration.Sliding,      // sliding window...
    SlidingRefreshTokenLifetime = 86400,                   // ...of 1 day
    AbsoluteRefreshTokenLifetime = 604800,                 // hard cap of 7 days
    UpdateAccessTokenClaimsOnRefresh = true,               // re-run the profile service on refresh

    AccessTokenLifetime = 900
}
```

Registration:
```csharp
builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(new IdentityResource[] { new IdentityResources.OpenId(), new IdentityResources.Profile() })
    .AddInMemoryApiScopes(new[] { new ApiScope("api") })
    .AddInMemoryClients(clients);
// Use a persistent operational store (EF Core AddOperationalStore) in production so refresh tokens survive restarts and are shared across nodes.
```

How it behaves:
- Each refresh returns a new refresh token, and the old one is consumed. Reusing a consumed token fails. Depending on version and options, reuse can be treated as a sign of theft and revoke the token family (you can customize this in `IRefreshTokenService`).
- Sliding: each use extends the expiry by 1 day, but never beyond 7 days from the original issue. If unused for over 1 day, the token expires.
- `UpdateAccessTokenClaimsOnRefresh` calls `IProfileService` again, so new access tokens contain current claims. `IsActiveAsync` is also checked.
- On mobile, because of rotation, store the newest refresh token atomically and handle network failures. Consider a short grace window if retries are common.
