# Where to revoke on refresh-token replay

**Not inside `AcceptConsumedTokenAsync`.** It runs *before* IdentityServer validates the DPoP proof binding of the refresh token. If you revoke there, anyone holding an old, stolen refresh token — **without** the DPoP private key — could trigger the revocation and log the user out everywhere (a denial-of-service vector). Use `AcceptConsumedTokenAsync` only to *decide* whether to let a consumed token through, with no side effects.

Also worth questioning: replay detection is mainly for public clients whose refresh tokens **can't** be sender-constrained. Your tokens are DPoP-bound, so a replay without the key is already rejected; a replay *with* the key means the key itself is compromised. Revoking on every replay may mostly hurt users (network retries). If security still wants it, do it after binding validation:

## Recommended pattern (v8+)

```csharp
// 1. Let consumed tokens through to validation, no side effects.
public class ReplayAwareRefreshTokenService(
    IRefreshTokenStore refreshTokenStore, IProfileService profile, TimeProvider timeProvider,
    PersistentGrantOptions options, ILogger<DefaultRefreshTokenService> logger)
    : DefaultRefreshTokenService(refreshTokenStore, profile, timeProvider, options, logger)
{
    protected override Task<bool> AcceptConsumedTokenAsync(RefreshToken refreshToken) => Task.FromResult(true);
}

// 2. Runs after DPoP binding is validated: revoke and reject.
public class RefreshTokenReplayValidator(
    IPersistedGrantService grants, ILogger<RefreshTokenReplayValidator> logger) : ICustomTokenRequestValidator
{
    public async Task ValidateAsync(CustomTokenRequestValidationContext context, CancellationToken cancellationToken)
    {
        var request = context.Result!.ValidatedRequest;
        if (request.GrantType != OidcConstants.GrantTypes.RefreshToken || request.RefreshToken?.ConsumedTime is null)
            return;

        logger.LogWarning("Refresh token replay for client {ClientId}, subject {Sub}",
            request.RefreshToken.ClientId, request.RefreshToken.SubjectId);

        if (request.RefreshToken.SubjectId is { } subjectId)
        {
            // all grants for this user (drop clientId/sessionId args to widen/narrow scope)
            await grants.RemoveAllGrantsAsync(subjectId, cancellationToken);
        }

        // Must fail, or IdentityServer issues new tokens for the replayed token
        context.Result = new TokenRequestValidationResult(request, OidcConstants.TokenErrors.InvalidGrant);
    }
}
```

## Registration

```csharp
// Register BEFORE AddIdentityServer()/AddServerSideSessions() (it decorates the existing IRefreshTokenService)
builder.Services.AddTransient<IRefreshTokenService, ReplayAwareRefreshTokenService>();

builder.Services.AddIdentityServer(options =>
    {
        options.PersistentGrants.DeleteOneTimeOnlyRefreshTokensOnUse = false; // keep consumed tokens so replays are detectable
    })
    .AddCustomTokenRequestValidator<RefreshTokenReplayValidator>()
    // .AddServerSideSessions() — optionally also end sessions / send back-channel logout
    ;
```

Requirements: the SPA client uses `RefreshTokenUsage = TokenUsage.OneTimeOnly` (with `ReUse` tokens are never "consumed"), and the operational store's `ConsumedTokenCleanupDelay` keeps consumed tokens long enough to detect replays. Optionally also end server-side sessions, send back-channel logout, and alert the user.
