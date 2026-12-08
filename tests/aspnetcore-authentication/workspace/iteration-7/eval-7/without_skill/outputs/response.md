# Auth cookie too large

ASP.NET Core already chunks large cookies (`ChunkingCookieManager`, `.AspNetCore.Cookies`, `C1`, `C2`...), but many chunks bloat every request and can exceed server header limits. Options, best first:

## 1. Don't keep claims you don't need
`GetClaimsFromUserInfoEndpoint = true` adds every userinfo claim. Remove/filter them:

```csharp
.AddOpenIdConnect(options =>
{
    // ...
    options.MapInboundClaims = false;           // short claim names instead of long URIs
    options.GetClaimsFromUserInfoEndpoint = true;

    options.ClaimActions.Clear();               // or remove selectively:
    options.ClaimActions.MapUniqueJsonKey("name", "name");
    options.ClaimActions.MapUniqueJsonKey("email", "email");
    options.ClaimActions.DeleteClaims("sid", "idp", "auth_time", "amr", "s_hash", "at_hash", "nonce");
});
```
Also request fewer scopes, and load app-specific data (permissions etc.) per request via `IClaimsTransformation` or a cache rather than persisting it. `MapInboundClaims = false` alone saves a lot because the XML URI claim types are long.

## 2. Don't store tokens in the cookie
`SaveTokens = true` puts id_token, access_token, refresh_token into the cookie — often the biggest part. If you need them, store them server-side (see 3), or set `SaveTokens = false` if you don't call APIs. The id_token is only needed as `id_token_hint` for logout.

## 3. Server-side session store (`ITicketStore`)
Keep the whole ticket on the server; the cookie only holds a session key.

```csharp
public class DistributedCacheTicketStore(IDistributedCache cache) : ITicketStore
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
        if (ticket.Properties.ExpiresUtc is { } exp) opts.SetAbsoluteExpiration(exp);
        return cache.SetAsync(key, TicketSerializer.Default.Serialize(ticket), opts);
    }

    public async Task<AuthenticationTicket?> RetrieveAsync(string key)
    {
        var bytes = await cache.GetAsync(key);
        return bytes is null ? null : TicketSerializer.Default.Deserialize(bytes);
    }

    public Task RemoveAsync(string key) => cache.RemoveAsync(key);
}

builder.Services.AddStackExchangeRedisCache(o => o.Configuration = "localhost"); // shared store for multiple instances
builder.Services.AddSingleton<ITicketStore, DistributedCacheTicketStore>();
builder.Services.AddOptions<CookieAuthenticationOptions>(CookieAuthenticationDefaults.AuthenticationScheme)
    .Configure<ITicketStore>((o, store) => o.SessionStore = store);
```
Use a distributed cache (Redis/SQL) in multi-instance deployments; in-memory loses sessions on restart. (Duende's BFF also provides server-side sessions out of the box.) Consider encrypting/protecting stored tickets since they contain tokens.

## 4. Other
- Use reference tokens or smaller access tokens from IdentityServer (fewer claims in the token).
- Raise server header limits only as a last resort.

Recommended combo: `MapInboundClaims = false` + claim pruning + server-side ticket store if you must keep tokens.
