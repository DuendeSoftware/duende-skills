# Where tokens live with server-side sessions, and in-memory stores

**On the server.** With server-side sessions the authentication ticket — claims, access token, **refresh token**, id token — is stored in the server-side session store. The browser's cookie (HTTP-only, Secure, SameSite, Data Protection–encrypted) only contains a session identifier. Without server-side sessions, the tokens are inside the (encrypted) cookie itself. Either way tokens are never accessible to JavaScript, but server-side sessions keep cookies small and let you revoke sessions server-side (e.g. back-channel logout).

**Is the in-memory store OK for a 3-node cluster? No.**
- It's per process: a request routed to a different node won't find the session → user appears logged out.
- It's not durable: restarts/deploys lose all sessions.
- Sticky sessions only mask it.

Use a persistent, shared store:

```csharp
// dotnet add package Duende.BFF.EntityFramework
builder.Services.AddBff()
    .ConfigureOpenIdConnect(o => { /* ... SaveTokens = true, offline_access */ })
    .AddEntityFrameworkServerSideSessions(options =>
        options.UseSqlServer(builder.Configuration.GetConnectionString("BffSessions")))
    .AddSessionCleanupBackgroundProcess();
```

(or a custom `IUserSessionStore` via `.AddServerSideSessions<T>()`, e.g. Redis). Since the store now holds refresh tokens, secure the database accordingly.

Also required in the cluster: a **shared Data Protection key ring** (`AddDataProtection().PersistKeysTo...().ProtectKeysWith...()`), otherwise node B can't decrypt the cookie issued by node A.
