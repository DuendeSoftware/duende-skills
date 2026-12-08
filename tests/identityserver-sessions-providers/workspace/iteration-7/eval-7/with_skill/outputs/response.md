# Expired session cleanup configuration

```csharp
builder.Services.AddIdentityServer(options =>
    {
        options.ServerSideSessions.RemoveExpiredSessions = true;                          // default true
        options.ServerSideSessions.RemoveExpiredSessionsFrequency = TimeSpan.FromMinutes(5); // default 10 min
        options.ServerSideSessions.RemoveExpiredSessionsBatchSize = 200;                   // default 100
        options.ServerSideSessions.FuzzExpiredSessionRemovalStart = true;                  // randomize first run (default true)
        options.ServerSideSessions.ExpiredSessionsTriggerBackchannelLogout = false;        // default false
    })
    .AddInMemoryIdentityResources(/* ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryClients(/* ... */)
    .AddOperationalStore(o => o.ConfigureDbContext = b => b.UseSqlServer(connectionString))
    .AddServerSideSessions();
```

## Notes
- **Fuzzing**: `FuzzExpiredSessionRemovalStart` delays each instance's first run by a random amount. This spreads instances out so they don't all scan the table at the same moment.
- **Back-channel logout**: `ExpiredSessionsTriggerBackchannelLogout = false` stops notifications to clients that *don't* coordinate their lifetime with the user session. Clients with `CoordinateLifetimeWithUserSession` (or the global `CoordinateClientLifetimesWithUserSession`) still have their tokens revoked and still get a back-channel logout when the session expires. To stop all notifications, leave coordination off (and don't set `BackChannelLogoutUri` on the clients).
- **Multi-node (8.1)**: if you use Spaces, a lease (`ServerSideSessions.Lease`) coordinates the cleanup so only one node runs it at a time. With **Duende Storage** as the operational store, this job doesn't run at all: Duende Storage's own purge (`StoragePurgeOptions.PurgeInterval`) deletes expired sessions instead, and the `RemoveExpiredSessions*` and `Fuzz…` options have no effect.
- All instances must share the operational store and the Data Protection keys.
