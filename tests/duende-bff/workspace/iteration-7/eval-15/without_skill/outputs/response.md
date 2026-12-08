# Where tokens live with server-side sessions

## Short answer
- **The tokens are on the server.** With `AddServerSideSessions()`, the whole authentication ticket (claims, and the access, refresh and id tokens saved by `SaveTokens = true`) goes into the session store (`IUserSessionStore`).
- **The cookie only holds a session key.** It's a small, data-protected cookie that contains a reference/session ID, not the tokens.
- **Without server-side sessions,** the tokens are inside the encrypted auth cookie, which may be split into chunks.

### Benefits of keeping tokens on the server
- Small cookies.
- Tokens never reach the browser, even encrypted.
- Sessions can be revoked on the server, for example through back-channel logout.
- You can query and terminate sessions.

## Is the in-memory store OK for a 3-node cluster?
**No.** The in-memory store (the default when you call `AddServerSideSessions()` without a persistent store) is per-process:

1. **Node affinity:** a session created on node A doesn't exist on B or C, so users look logged out whenever the load balancer routes them elsewhere.
2. **Restarts and deploys:** all sessions are lost on every restart or deploy.
3. **Back-channel logout:** it only reaches the node that receives the logout request.
4. **Token refresh:** refreshed tokens are written only on one node, so refresh tokens can end up rotated inconsistently.

Sticky sessions hide problem 1 but not the others. In-memory is for development only.

## Production setup
Use a shared, durable store, and also share Data Protection keys across the nodes:

```csharp
builder.Services.AddBff()
    .AddEntityFrameworkServerSideSessions(o =>
        o.UseSqlServer(builder.Configuration.GetConnectionString("BffSessions")));
// or a custom IUserSessionStore (for example Redis)

builder.Services.AddDataProtection()
    .SetApplicationName("my-bff")
    .PersistKeysToDbContext<DataProtectionKeysContext>(); // or Redis / Azure Blob + Key Vault

builder.Services.Configure<BffOptions>(o =>
{
    o.EnableSessionCleanup = true;
    o.SessionCleanupInterval = TimeSpan.FromMinutes(10);
});
```

All three nodes need the same session store and the same data protection key ring. Without both, the session cookie can't be decrypted on another node.
