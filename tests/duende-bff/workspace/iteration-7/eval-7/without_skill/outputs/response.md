# Fixing random logouts across 3 BFF instances

## Root cause
Each instance has its own **ASP.NET Core Data Protection key ring**. By default it's stored in the local file system or in memory in containers. The auth cookie (and the OIDC state/correlation cookies) is encrypted with the keys of the instance that issued it. When a request lands on another instance, that instance can't decrypt the cookie, so the user looks anonymous and has to sign in again.

If you use server-side sessions with the **in-memory** store, there's a second cause: the session only exists on the instance that created it.

## Fix
1. **Share the Data Protection keys** across all instances, and use the same application name.
2. **Use a shared server-side session store** (EF Core/SQL, or Redis through a custom `IUserSessionStore`), or no server-side sessions at all. Never use in-memory with more than one instance.
3. Sticky sessions are at most a band-aid. They don't survive restarts or scale-in.

```csharp
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);
var cs = builder.Configuration.GetConnectionString("Bff");

// 1. Shared Data Protection keys
builder.Services.AddDbContext<KeysContext>(o => o.UseSqlServer(cs));
builder.Services.AddDataProtection()
    .SetApplicationName("my-bff")                 // identical on all instances
    .PersistKeysToDbContext<KeysContext>();       // or .PersistKeysToStackExchangeRedis(redis, "DP-Keys")
    // .ProtectKeysWithCertificate(cert)          // encrypt keys at rest

// 2. Shared session store
builder.Services.AddBff()
    .ConfigureOpenIdConnect(o =>
    {
        o.Authority = "https://idp.example.com";
        o.ClientId = "spa-bff-client";
        o.ClientSecret = "secret";
        o.ResponseType = "code";
        o.SaveTokens = true;
        o.Scope.Add("offline_access");
    })
    .AddEntityFrameworkServerSideSessions(o => o.UseSqlServer(cs));

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseForwardedHeaders();   // if TLS terminates at the load balancer
app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.MapGet("/", () => "Hello World");
app.Run();

public class KeysContext(DbContextOptions<KeysContext> o) : DbContext(o), IDataProtectionKeyContext
{
    public DbSet<DataProtectionKey> DataProtectionKeys => Set<DataProtectionKey>();
}
```

You need the package `Microsoft.AspNetCore.DataProtection.EntityFrameworkCore`, or `...StackExchangeRedis` for Redis, plus `Duende.BFF.EntityFramework`.

## Also check
- **Forwarded headers:** with `UseForwardedHeaders`, the scheme and host are correct, so `redirect_uri` and `Secure` cookies work behind the load balancer.
- **Token refresh:** concurrent refreshes from several instances can break when refresh tokens are one-time-use. A shared session store helps here.
