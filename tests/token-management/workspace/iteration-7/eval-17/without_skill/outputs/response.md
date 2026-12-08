# Distributed concurrency control and multiple resources

The library serializes refreshes per **refresh token**, so that concurrent requests don't redeem the same refresh token twice (important with one-time-use / rotating refresh tokens). If your `IUserTokenRequestConcurrencyControl` lock key is just the refresh token, then requests for *different resources* using the same refresh token will block each other — which is actually correct if refresh tokens rotate, but the result of one refresh must not be reused as the token for another resource.

What to change:

1. **Lock key**: keep the refresh token (hashed! never put raw refresh tokens into a distributed lock key/Redis) as the lock key when refresh tokens are one-time-use — all refreshes for the same RT must be serialized regardless of resource, because the first refresh invalidates the RT. If refresh tokens are reusable, you may include the resource in the key (`hash(rt) + resource`) to allow parallelism.
2. **Don't share results across resources**: if your implementation de-duplicates (returns the in-flight result to waiters), include the resource (and scope) in the key for the *result*, otherwise a caller asking for resource B gets resource A's access token.
3. **Rotation**: after acquiring the lock, re-read the stored token — the RT may have been rotated by the previous holder; use the new RT and store the new one for all resources (the user's token store keeps per-resource access tokens but a single refresh token).
4. Use lock timeouts/lease expiration so a crashed instance doesn't deadlock users, and make lock acquisition cancellable.

```csharp
public class RedisUserTokenConcurrency(IDatabase redis) : IUserTokenRequestConcurrencyControl
{
    public async Task<T> ExecuteAsync<T>(string refreshToken, string? resource, Func<Task<T>> action, CancellationToken ct)
    {
        var key = "atm:lock:" + Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(refreshToken)));
        var lockId = Guid.NewGuid().ToString();
        while (!await redis.LockTakeAsync(key, lockId, TimeSpan.FromSeconds(30)))
            await Task.Delay(100, ct);
        try { return await action(); }  // action re-reads store and refreshes if still needed
        finally { await redis.LockReleaseAsync(key, lockId); }
    }
}
```

(Adapt the signature to the interface in your installed version.)
