# Distributed `IUserTokenRequestConcurrencyControl` with per-resource requests (v4.3+)

## The problem
Since v4.3 the library calls the overload that takes parameters:

```csharp
Task<TokenResult<UserToken>> ExecuteWithConcurrencyControlAsync(
    UserRefreshToken key,
    UserTokenRequestParameters parameters,
    Func<Task<TokenResult<UserToken>>> tokenRetriever,
    CancellationToken ct);
```

It's a default interface method that just calls your old overload and **ignores `parameters`**. So your code still compiles, but your lock key is probably only the refresh token. Concurrent requests for *different* resources or scopes with the same refresh token are then merged: a caller asking for resource B can get the token minted for resource A.

## The fix
Override the parameters overload. Build the distributed lock key, and the result-sharing key, from a stable hash of **all** of these values:
- refresh token
- DPoP key
- resource
- scope
- challenge scheme
- sign-in scheme
- any client assertion the caller supplied
- additional parameters

```csharp
public sealed class RedisUserTokenConcurrencyControl(IDistributedLock locks)
    : IUserTokenRequestConcurrencyControl
{
    public Task<TokenResult<UserToken>> ExecuteWithConcurrencyControlAsync(
        UserRefreshToken key, Func<Task<TokenResult<UserToken>>> tokenRetriever, CancellationToken ct)
        => ExecuteWithConcurrencyControlAsync(key, new UserTokenRequestParameters(), tokenRetriever, ct);

    public async Task<TokenResult<UserToken>> ExecuteWithConcurrencyControlAsync(
        UserRefreshToken key,
        UserTokenRequestParameters parameters,
        Func<Task<TokenResult<UserToken>>> tokenRetriever,
        CancellationToken ct)
    {
        var lockKey = $"token-refresh:{ComputeHash(key, parameters)}";
        await using var handle = await locks.AcquireAsync(lockKey, TimeSpan.FromSeconds(30), ct);
        return await tokenRetriever();
    }

    private static string ComputeHash(UserRefreshToken key, UserTokenRequestParameters p)
    {
        using var sha = System.Security.Cryptography.IncrementalHash.CreateHash(
            System.Security.Cryptography.HashAlgorithmName.SHA256);

        void Add(string? v)
        {
            var bytes = System.Text.Encoding.UTF8.GetBytes(v ?? string.Empty);
            sha.AppendData(BitConverter.GetBytes(v is null ? -1 : bytes.Length)); // length prefix
            sha.AppendData(bytes);
        }

        Add(key.RefreshToken.ToString());
        Add(key.DPoPJsonWebKey?.ToString());
        Add(p.Resource?.ToString());
        Add(p.Scope?.ToString());
        Add(p.ChallengeScheme?.ToString());
        Add(p.SignInScheme?.ToString());
        Add(p.Assertion?.Value);
        foreach (var kv in (p.Parameters ?? new()).OrderBy(x => x.Key, StringComparer.Ordinal))
        {
            Add(kv.Key);
            Add(kv.Value);
        }

        return Convert.ToHexString(sha.GetHashAndReset());
    }
}
```

Key points:
- **Use SHA-256 with a length prefix on each value**, not `string.GetHashCode()`. `GetHashCode` is randomized per process, so it isn't stable across servers.
- Don't put the raw refresh token in a Redis key.
- Exact property names may differ slightly between versions. Hash every field that can make the token request different.

## Refresh token rotation
Requests with different parameters will now hit the token endpoint **concurrently with the same refresh token**. That works only with **reusable** refresh tokens (IdentityServer default `RefreshTokenUsage.ReUse`).

Combining resource or scope isolation with **one-time-use (rotating) refresh tokens is not supported**: the first refresh invalidates the token, and the parallel request fails. Either switch the client to `ReUse`, or don't request multiple resources with the same refresh token.
