# Custom `IServerSideSessionStore` (Redis)

## Registration

```csharp
// Two-step: enable sessions, then plug in the store
builder.Services.AddIdentityServer()
    // ... clients/resources
    .AddServerSideSessions()
    .AddServerSideSessionStore<RedisServerSideSessionStore>();

// One-step: equivalent
builder.Services.AddIdentityServer()
    // ...
    .AddServerSideSessions<RedisServerSideSessionStore>();

builder.Services.AddSingleton<IConnectionMultiplexer>(
    ConnectionMultiplexer.Connect(builder.Configuration.GetConnectionString("Redis")!));
```

Register `AddServerSideSessions` **after** any custom `IRefreshTokenService`, because the order of service registration matters.

## Store skeleton

```csharp
using Duende.IdentityServer.Stores;
using StackExchange.Redis;

public class RedisServerSideSessionStore(IConnectionMultiplexer redis) : IServerSideSessionStore
{
    public Task CreateSessionAsync(ServerSideSession session, CancellationToken ct = default) { /* SET key + index sets */ throw new NotImplementedException(); }
    public Task<ServerSideSession?> GetSessionAsync(string key, CancellationToken ct = default) => throw new NotImplementedException();
    // 8.1: returns bool — compare Version, write and increment atomically (Lua script / WATCH-MULTI)
    public Task<bool> UpdateSessionAsync(ServerSideSession session, CancellationToken ct = default) => throw new NotImplementedException();
    public Task DeleteSessionAsync(string key, CancellationToken ct = default) => throw new NotImplementedException();
    public Task<IReadOnlyCollection<ServerSideSession>> GetSessionsAsync(SessionFilter filter, CancellationToken ct = default) => throw new NotImplementedException();
    public Task DeleteSessionsAsync(SessionFilter filter, CancellationToken ct = default) => throw new NotImplementedException();
    // Must only return sessions this call actually removed (multi-node safety)
    public Task<IReadOnlyCollection<ServerSideSession>> GetAndRemoveExpiredSessionsAsync(int count, CancellationToken ct = default) => throw new NotImplementedException();
    public Task<QueryResult<ServerSideSession>> QuerySessionsAsync(SessionQuery? filter = null, CancellationToken ct = default) => throw new NotImplementedException();
}
```

Redis-specific points:
- Keep secondary indexes as sets: `sub:{subjectId}` → keys, `sid:{sessionId}` → keys, plus a display-name index.
- Keep a sorted set scored by expiry so you can find expired sessions quickly.
- Use atomic `SREM`/`ZREM`/`DEL` operations (or a Lua script) in `GetAndRemoveExpiredSessionsAsync`, so that two nodes never both claim the same session.
- **8.1 concurrency**: `UpdateSessionAsync` returns `false` if `Version` changed since the session was read, or if the session was removed. In that case don't write the update. Otherwise increment `Version` in the same atomic step. `Version == 0` disables the check.

## What is stored
Each `ServerSideSession` record holds:
- `Key`: the reference stored in the cookie.
- `Scheme`.
- `SubjectId`, `SessionId` and `DisplayName`.
- `Created`, `Renewed` and `Expires`.
- `Version` (8.1).
- `Ticket`: the serialized ASP.NET Core `AuthenticationTicket`, meaning all claims plus `AuthenticationProperties.Items` (including the list of client ids and any custom metadata). The ticket is **protected with Data Protection**, so share the keys across nodes.

## Queryable indices
| Index | Source |
|---|---|
| Subject ID | the `sub` claim |
| Session ID | the `sid` claim |
| Display name | the claim set in `ServerSideSessions.UserDisplayNameClaimType`. It's null by default for PII reasons, so set it explicitly, e.g. `"name"`. |

`SessionFilter` and `SessionQuery` (and therefore `ISessionManagementService`) only work over these indices. Custom ticket items aren't indexed. `SessionQuery` paging uses `ResultsToken`, `CountRequested` and `RequestPriorResults`, so your Redis store has to implement token-based paging.
