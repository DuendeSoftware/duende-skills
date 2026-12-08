# Where do tokens live with server-side sessions?

## On the server, not in the cookie
With server-side sessions turned on (`AddServerSideSessions()` / `AddEntityFrameworkServerSideSessions()`), the authentication ticket is stored in the session store. That includes the claims, the **access token**, the **refresh token**, and the ID token. The browser's HTTP-only, Secure, SameSite cookie only carries a **session ID** (encrypted with Data Protection).

Compared with the default cookie-only mode, where the encrypted ticket and tokens sit inside the (chunked) cookie:
- Cookies stay small.
- Tokens, including long-lived refresh tokens, never leave the server, not even in encrypted form.
- You can revoke sessions from the server, back-channel logout works, and you can query and clean up sessions.

In both modes the browser and JavaScript can't read the tokens.

## Is the in-memory store OK for a 3-node cluster? **No.**
The in-memory store (`.AddServerSideSessions()` without a persistent implementation):
- **Isn't shared.** Node A creates the session and node B can't find it. The user appears logged out at random, and since the refresh token lives only in A's memory, token refresh fails on the other nodes too.
- **Isn't durable.** Every restart or deployment logs out everyone on that node.

Use a persistent, shared store:

```csharp
// dotnet add package Duende.BFF.EntityFramework
builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        // ... SaveTokens = true, offline_access ...
    })
    .AddEntityFrameworkServerSideSessions(options =>
        options.UseSqlServer(builder.Configuration.GetConnectionString("BffSessions")))
    .AddSessionCleanupBackgroundProcess();   // removes expired sessions (default every 10 min)
```

```bash
dotnet ef migrations add UserSessions -o Migrations -c SessionDbContext
dotnet ef database update
```

(Or implement `IUserSessionStore` on Redis or similar and register it with `.AddServerSideSessions<YourStore>()`.)

Also required for 3 nodes: a **shared Data Protection key ring**, because the session-ID cookie is still encrypted.

```csharp
builder.Services.AddDataProtection()
    .SetApplicationName("my-bff")
    .PersistKeysToDbContext<KeysDbContext>(); // or Azure Blob + Key Vault, etc.
```

Treat the session store as sensitive. It holds refresh tokens, so restrict access to the database and encrypt it at rest.
