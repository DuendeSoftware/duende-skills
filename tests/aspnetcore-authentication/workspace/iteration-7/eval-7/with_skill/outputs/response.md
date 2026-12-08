# Auth cookie over 4KB

With `SaveTokens = true`, the cookie holds the id_token, access_token and refresh_token. Add many userinfo claims on top, and the encrypted ticket goes past 4KB. ASP.NET Core splits it into chunks (`.AspNetCore.Cookies`, `C1`, `C2`…). That still inflates every request, and it can hit header and server limits. Your options, from most to least effective:

## 1. Store the ticket on the server (`ITicketStore` / `SessionStore`)
With a session store, the cookie holds only a session key, and the full ticket (claims and tokens) lives in a cache. There is no built-in distributed store; you implement `ITicketStore`:

```csharp
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.Extensions.Caching.Distributed;

public sealed class DistributedCacheTicketStore(IDistributedCache cache) : ITicketStore
{
    private const string Prefix = "authticket-";

    public async Task<string> StoreAsync(AuthenticationTicket ticket)
    {
        var key = Prefix + Guid.NewGuid().ToString("N");
        await RenewAsync(key, ticket);
        return key;
    }

    public Task RenewAsync(string key, AuthenticationTicket ticket)
    {
        var opts = new DistributedCacheEntryOptions();
        if (ticket.Properties.ExpiresUtc is { } exp) opts.AbsoluteExpiration = exp;
        return cache.SetAsync(key, TicketSerializer.Default.Serialize(ticket), opts);
    }

    public async Task<AuthenticationTicket?> RetrieveAsync(string key)
    {
        var bytes = await cache.GetAsync(key);
        return bytes is null ? null : TicketSerializer.Default.Deserialize(bytes);
    }

    public Task RemoveAsync(string key) => cache.RemoveAsync(key);
}
```

The cache contents include tokens. If they must be protected at rest, encrypt the bytes with `IDataProtector`.

Wire it up:

```csharp
builder.Services.AddStackExchangeRedisCache(o => o.Configuration = "localhost:6379");
builder.Services.AddSingleton<ITicketStore, DistributedCacheTicketStore>();

builder.Services.AddOptions<CookieAuthenticationOptions>(CookieAuthenticationDefaults.AuthenticationScheme)
    .Configure<ITicketStore>((options, store) => options.SessionStore = store);
```

Use a shared cache such as Redis or SQL when you run more than one instance.

## 2. Keep fewer claims
Filter out claims you don't need, from both the ID token and userinfo:

```csharp
.AddOpenIdConnect("oidc", options =>
{
    // ...
    options.GetClaimsFromUserInfoEndpoint = true;
    options.MapInboundClaims = false;

    // Drop protocol and noise claims
    options.ClaimActions.DeleteClaims("sid", "idp", "auth_time", "amr", "s_hash", "at_hash", "nonce");

    // Userinfo JSON values are only kept when mapped. Map only what you need:
    options.ClaimActions.Clear();
    options.ClaimActions.MapUniqueJsonKey("name", "name");
    options.ClaimActions.MapUniqueJsonKey("email", "email");
    options.ClaimActions.MapJsonKey("role", "role");
});
```

Also ask for fewer scopes (`options.Scope.Clear()` and add only what you need). Configure the IdentityServer identity resources so they don't emit large claims. Load app-specific data on demand (`IClaimsTransformation` or a DB lookup) instead of storing it in the cookie.

## 3. Don't store tokens you don't need
- **Not calling APIs:** if you don't call APIs, set `SaveTokens = false`. The id_token is then only needed as `id_token_hint` at logout.
- **Calling APIs:** if you do call APIs, keep `SaveTokens = true` together with option 1. Use **Duende.AccessTokenManagement**, which manages refresh and caching for you.

## 4. Use IdentityServer server-side sessions / BFF
Duende IdentityServer server-side sessions, and the Duende BFF server-side session store, keep session data on the server. The browser cookie stays small, and you also get session management and back-channel logout.

## Recommended set-up
Combine option 1 (`SessionStore`) with option 2 (claim filtering). The cookie drops to around 100–200 bytes no matter how many tokens or claims there are, and the ticket in the store stays lean.
