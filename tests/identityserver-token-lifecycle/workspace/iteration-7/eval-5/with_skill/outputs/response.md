# Resilient one-time refresh tokens for `mobile_app`

First, note: `ReUse` is the default since v7 precisely because one-time rotation has limited security benefit and breaks on network failures. If you must keep `OneTime`, add a grace period.

## ResilientRefreshTokenService.cs

```csharp
using Duende.IdentityServer.Configuration;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using Duende.IdentityServer.Stores;
using Microsoft.Extensions.Logging;

public class ResilientRefreshTokenService : DefaultRefreshTokenService
{
    private static readonly TimeSpan GracePeriod = TimeSpan.FromSeconds(30);
    private readonly TimeProvider _timeProvider;

    public ResilientRefreshTokenService(
        IRefreshTokenStore refreshTokenStore,
        IProfileService profile,
        TimeProvider timeProvider,
        PersistentGrantOptions options,
        ILogger<DefaultRefreshTokenService> logger)
        : base(refreshTokenStore, profile, timeProvider, options, logger)
    {
        _timeProvider = timeProvider;
    }

    // Decide only; no side effects here (runs before DPoP/mTLS binding checks)
    protected override Task<bool> AcceptConsumedTokenAsync(RefreshToken refreshToken)
    {
        if (refreshToken.ConsumedTime is not { } consumedAt)
            return Task.FromResult(false);

        var now = _timeProvider.GetUtcNow().UtcDateTime;
        return Task.FromResult(now - consumedAt < GracePeriod);
    }
}
```

## Program.cs

```csharp
using Duende.IdentityServer.Services;
using Microsoft.Extensions.DependencyInjection.Extensions;

// register before AddIdentityServer (and before AddServerSideSessions, which decorates it)
builder.Services.TryAddTransient<IRefreshTokenService, ResilientRefreshTokenService>();

builder.Services.AddIdentityServer(options =>
    {
        // consumed one-time tokens are marked consumed, not deleted, so they can be accepted in the grace window
        options.PersistentGrants.DeleteOneTimeOnlyRefreshTokensOnUse = false;
    })
    .AddInMemoryClients(new List<Client>
    {
        // ... web_app, m2m_client ...
        new Client
        {
            ClientId = "mobile_app",
            ClientName = "Mobile Application",
            AllowedGrantTypes = GrantTypes.Code,
            RequireClientSecret = false,
            RedirectUris = { "myapp://callback" },
            PostLogoutRedirectUris = { "myapp://signout" },
            AllowedScopes = { "openid", "profile", "api1" },
            RequirePkce = true,
            AllowOfflineAccess = true,
            RefreshTokenUsage = TokenUsage.OneTimeOnly,
            RefreshTokenExpiration = TokenExpiration.Sliding,
            SlidingRefreshTokenLifetime = 86400,
            AbsoluteRefreshTokenLifetime = 2592000
        }
    })
    // ... scopes / resources / users ...
    .AddOperationalStore(options => // 8.1+: AddEntityFrameworkOperationalStore
    {
        options.ConfigureDbContext = b => b.UseSqlServer(connectionString,
            sql => sql.MigrationsAssembly(typeof(Program).Assembly.FullName));
        options.EnableTokenCleanup = true;
        options.TokenCleanupInterval = 3600;
        options.RemoveConsumedTokens = true;
        options.ConsumedTokenCleanupDelay = 300; // keep consumed tokens well beyond the 30s grace period
    });
```

Notes:
- `DeleteOneTimeOnlyRefreshTokensOnUse = false` is essential; otherwise there's no consumed record to accept.
- `ConsumedTokenCleanupDelay` must exceed the grace period.
- If you later want replay revocation, do it in an `ICustomTokenRequestValidator` (runs after key-binding validation), not inside `AcceptConsumedTokenAsync`.
