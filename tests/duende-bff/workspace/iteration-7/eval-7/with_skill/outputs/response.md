# Random logouts across 3 BFF instances

Two per-instance state stores are breaking you:

1. **Data Protection keys** – the auth cookie (and OIDC correlation/nonce cookies) are encrypted with Data Protection. By default every instance has its own key ring, so a cookie issued by instance A can't be decrypted by B → user seen as anonymous.
2. **Server-side sessions** – if you use `AddServerSideSessions()` (in-memory), the session only exists on the instance that created it.

## Fix

```csharp
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;

// 1. Shared, protected key ring + common application name
builder.Services.AddDataProtection()
    .SetApplicationName("my-bff")
    .PersistKeysToDbContext<DataProtectionKeysContext>();   // or:
    // .PersistKeysToAzureBlobStorage(...).ProtectKeysWithAzureKeyVault(...)
    // .PersistKeysToStackExchangeRedis(...)

// 2. Shared, durable server-side session store
builder.Services.AddBff()
    .ConfigureOpenIdConnect(options => { /* ... */ })
    .AddEntityFrameworkServerSideSessions(options =>
        options.UseSqlServer(builder.Configuration.GetConnectionString("BffSessions")))
    .AddSessionCleanupBackgroundProcess();
```

```csharp
// ❌ broken in clusters
builder.Services.AddDataProtection();           // keys per instance
builder.Services.AddBff().AddServerSideSessions(); // in-memory sessions
```

Also: every instance must use the same keys (not ephemeral/container-local filesystem) and protect them at rest; if behind a TLS-terminating LB configure forwarded headers. Sticky sessions only mask the problem (restarts/scale-out still log people out). See https://docs.duendesoftware.com/general/data-protection/.
