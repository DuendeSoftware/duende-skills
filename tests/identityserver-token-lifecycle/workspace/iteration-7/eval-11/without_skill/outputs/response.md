# Revoking all grants on refresh token replay

In Duende IdentityServer the hook for this is `DefaultRefreshTokenService.AcceptConsumedTokenAsync(RefreshToken)`. It's called when a client presents a refresh token that was already consumed (one-time-use rotation). Returning `false` rejects the request.

Your colleague is broadly right about *where* to detect it, but I'd avoid doing heavy side effects inline without care:
- `AcceptConsumedTokenAsync` is a decision method ("accept or not"). Keep it returning `false`, and trigger revocation from there, but delegate the work to a dedicated service (e.g. `IPersistedGrantService` / `IPersistedGrantStore.RemoveAllAsync`) so it's testable.
- Beware false positives: legitimate retries after a network drop also present a consumed token. If you have a grace period, only revoke after it has elapsed.
- For DPoP-bound tokens a replay from a different key is already rejected by proof validation; a replay with the *same* key indicates the key itself is compromised (or a client bug), so revoking is reasonable.
- Revoke the user's grants for that client (or all clients, per policy) and optionally end server-side sessions.

```csharp
public class ReplayDetectingRefreshTokenService : DefaultRefreshTokenService
{
    private readonly IPersistedGrantStore _grants;
    private readonly ILogger<ReplayDetectingRefreshTokenService> _log;

    public ReplayDetectingRefreshTokenService(
        IRefreshTokenStore refreshTokenStore,
        IProfileService profile,
        IClock clock,
        IPersistedGrantStore grants,
        ILogger<DefaultRefreshTokenService> logger,
        ILogger<ReplayDetectingRefreshTokenService> log)
        : base(refreshTokenStore, profile, clock, logger)
    {
        _grants = grants;
        _log = log;
    }

    protected override async Task<bool> AcceptConsumedTokenAsync(RefreshToken refreshToken)
    {
        _log.LogWarning("Refresh token replay detected for sub {Sub}, client {Client}",
            refreshToken.SubjectId, refreshToken.ClientId);

        await _grants.RemoveAllAsync(new PersistedGrantFilter
        {
            SubjectId = refreshToken.SubjectId
            // ClientId = refreshToken.ClientId  // narrow if policy prefers
        });

        return false;
    }
}

// Program.cs
builder.Services.AddIdentityServer()
    // ...
    .AddRefreshTokenService<ReplayDetectingRefreshTokenService>(); // or services.AddTransient<IRefreshTokenService, ...>()
```

Make sure the operational store keeps consumed tokens (`RemoveConsumedTokens = false` or a `ConsumedTokenCleanupDelay`) — otherwise a consumed token is deleted and the replay looks like an unknown token, so this hook never fires. Constructor signatures vary between versions; adjust to the base class in your version.
