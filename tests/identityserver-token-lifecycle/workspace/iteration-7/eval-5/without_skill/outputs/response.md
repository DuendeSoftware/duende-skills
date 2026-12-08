# Grace period for one-time refresh tokens

## Custom refresh token service

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using Duende.IdentityServer.Stores;

public class GracePeriodRefreshTokenService : DefaultRefreshTokenService
{
    private static readonly TimeSpan GracePeriod = TimeSpan.FromSeconds(30);

    public GracePeriodRefreshTokenService(
        IRefreshTokenStore refreshTokenStore,
        IProfileService profile,
        IClock clock,
        ILogger<DefaultRefreshTokenService> logger)
        : base(refreshTokenStore, profile, clock, logger)
    {
    }

    protected override Task<bool> AcceptConsumedTokenAsync(RefreshToken refreshToken)
    {
        if (refreshToken.ConsumedTime is { } consumed)
        {
            var now = Clock.UtcNow.UtcDateTime;
            if (now - consumed <= GracePeriod)
            {
                Logger.LogInformation(
                    "Accepting consumed refresh token within grace period for client {ClientId}",
                    refreshToken.ClientId);
                return Task.FromResult(true);
            }
        }

        Logger.LogWarning("Rejected consumed refresh token (possible replay) for client {ClientId}",
            refreshToken.ClientId);
        return Task.FromResult(false);
    }
}
```

(Constructor signature differs slightly between Duende versions — match your version's `DefaultRefreshTokenService`.)

## Program.cs

```csharp
new Client
{
    ClientId = "mobile_app",
    ClientName = "Mobile Application",
    AllowedGrantTypes = GrantTypes.Code,
    RequireClientSecret = false,
    RedirectUris = { "myapp://callback" },
    PostLogoutRedirectUris = { "myapp://signout" },
    AllowedScopes = { "openid", "profile", "api1", "offline_access" },
    RequirePkce = true,
    AllowOfflineAccess = true,
    RefreshTokenUsage = TokenUsage.OneTimeOnly
}
```

```csharp
builder.Services.AddIdentityServer()
    .AddInMemoryClients(/* ... */)
    // ... scopes, resources, users ...
    .AddOperationalStore(options =>
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(typeof(Program).Assembly.GetName().Name));

        options.EnableTokenCleanup = true;
        options.TokenCleanupInterval = 3600;
        // Keep consumed tokens so the grace period check can find them
        options.RemoveConsumedTokens = true;
        options.ConsumedTokenCleanupDelay = 300; // seconds, well beyond the 30s grace
    })
    .AddRefreshTokenService<GracePeriodRefreshTokenService>();
```

Without a delay (or with `RemoveConsumedTokens` immediately removing them), the consumed token would be gone and the client's retry would fail. Also ensure `IdentityServerOptions.PersistentGrants.DeleteOneTimeOnlyRefreshTokensOnUse` (newer versions) is `false` so consumed tokens are marked rather than deleted.
