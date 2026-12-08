# Custom Redis IServerSideSessionStore

## One-step registration

```csharp
builder.Services.AddIdentityServer()
    // ... resources, clients ...
    .AddServerSideSessions<RedisServerSideSessionStore>();
```

## Two-step registration

```csharp
builder.Services.AddIdentityServer()
    // ...
    .AddServerSideSessions()                                   // turns on the feature
    .AddServerSideSessionStore<RedisServerSideSessionStore>(); // replaces the store
```

Register your Redis connection too:

```csharp
builder.Services.AddSingleton<IConnectionMultiplexer>(
    ConnectionMultiplexer.Connect(builder.Configuration.GetConnectionString("Redis")!));
```

## Store skeleton

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Stores;

public class RedisServerSideSessionStore : IServerSideSessionStore
{
    public Task CreateSessionAsync(ServerSideSession session, CancellationToken ct = default) => ...;
    public Task<ServerSideSession?> GetSessionAsync(string key, CancellationToken ct = default) => ...;
    public Task UpdateSessionAsync(ServerSideSession session, CancellationToken ct = default) => ...;
    public Task DeleteSessionAsync(string key, CancellationToken ct = default) => ...;

    public Task<IReadOnlyCollection<ServerSideSession>> GetSessionsAsync(SessionFilter filter, CancellationToken ct = default) => ...;
    public Task DeleteSessionsAsync(SessionFilter filter, CancellationToken ct = default) => ...;

    public Task<IReadOnlyCollection<ServerSideSession>> GetAndRemoveExpiredSessionsAsync(int count, CancellationToken ct = default) => ...;

    public Task<QueryResult<ServerSideSession>> QuerySessionsAsync(SessionQuery? filter = null, CancellationToken ct = default) => ...;
}
```

## What's stored in `ServerSideSession`

| Property | Meaning |
|---|---|
| `Key` | Unique key, the ID stored in the cookie |
| `Scheme` | Authentication scheme of the ticket |
| `SubjectId` | `sub` claim |
| `SessionId` | `sid` claim |
| `DisplayName` | From `UserDisplayNameClaimType`, if configured |
| `Created`, `Renewed`, `Expires` | Timestamps (`Expires` can be null) |
| `Ticket` | The data-protected, serialized `AuthenticationTicket` (claims and properties, including client list) |

## Queryable indices

Your store should support efficient lookups by:
- `Key`, the primary lookup
- `SubjectId`
- `SessionId`
- `DisplayName`, used by `QuerySessionsAsync`, which typically does a "contains" match
- `Expires`, which the cleanup job uses through `GetAndRemoveExpiredSessionsAsync`

In Redis, keep a hash per key and secondary sets such as `sub:{id}`, `sid:{id}` and a sorted set scored by expiry. Display-name search and paging (`ResultsToken`) are harder in Redis. Consider RediSearch for those.

The ticket is protected with ASP.NET Core Data Protection. Share the keys across instances, or other instances can't read the sessions.
