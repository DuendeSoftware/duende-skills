# Expired session cleanup configuration

```csharp
builder.Services.AddIdentityServer(options =>
    {
        options.ServerSideSessions.RemoveExpiredSessions = true;
        options.ServerSideSessions.RemoveExpiredSessionsFrequency = TimeSpan.FromMinutes(5);
        options.ServerSideSessions.RemoveExpiredSessionsBatchSize = 200;

        // Random delay before the first run so instances don't all clean up at once
        options.ServerSideSessions.FuzzExpiredSessionRemovalStart = true;

        // Clients can't handle back-channel logout
        options.ServerSideSessions.ExpiredSessionsTriggerBackchannelLogout = false;
    })
    .AddInMemoryIdentityResources(/* ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryClients(/* ... */)
    .AddOperationalStore(o =>
        o.ConfigureDbContext = b => b.UseSqlServer(connectionString))
    .AddServerSideSessions();
```

Notes:
- The cleanup runs as a hosted background service on every instance. The random start spreads the runs out. Deleting in batches keeps each transaction small.
- If many instances still conflict, enable cleanup on only one instance, for example by driving `RemoveExpiredSessions` from configuration.
- With back-channel logout disabled, clients only find out the user's session ended when they next interact with IdentityServer, for example on a refresh or on silent login.
