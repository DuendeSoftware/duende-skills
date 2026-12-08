# Should unknown tenant paths fall back to the default space?

**Usually not.** The 404 is the safe default and is working as designed.

## What `FallbackToDefault = true` does

- Requests that **don't use the space prefix** and match no space (for example `https://login.example.com/connect/authorize` or an unknown origin) are served by the **default space**, which is data pool `0`.
- Requests that **use the space prefix** but name a space that doesn't exist (for example `/t/unknown-tenant`) **still return 404** either way. So if your colleague is trying to fix 404s on `/t/<typo>`, this setting won't help.

## Why it's risky

- **Isolation.** A request meant for a tenant that doesn't exist, was mistyped, or has been disabled or deleted gets quietly served by another security domain. That domain has its own clients, sessions and issuer. Users could sign in to the wrong tenant, and clients could receive tokens with an unexpected `iss`.
- **Hidden misconfiguration.** A wrong origin, a lowercase or uppercase mismatch (`/t/Acme` is a 404 by design), or bad forwarded headers would no longer show up as errors. Requests would simply land in the default space.
- **Forwarded headers.** If forwarded headers come from an untrusted source, an attacker could push requests into the default space.

## When it's reasonable

Enable it only if the default space is a deliberate, intended landing zone. A typical case is a migration where the existing non-tenant host keeps serving the original IdentityServer data while new tenants use `/t/...` or their own origins. Write that decision down as an isolation choice.

```csharp
.AddSpaces(options =>
{
    options.FallbackToDefault = false; // keep strict 404 (default)
});
```

## Fix the 404s instead

1. Check that the space exists and is enabled: `ISpaceAdmin.QueryAsync` or `GetAsync`.
2. Match patterns must be lowercase. Origins need the scheme and any non-default port, with no trailing slash. Paths are `/name`, which becomes `/t/name`.
3. Middleware order: `UseForwardedHeaders()`, then `UseSpaceResolution()`, then `UseRouting()`, then `UseIdentityServer()`. Set `KnownProxies` so the resolver sees the real public host.
4. Clients should use the space URL as their authority. They can't select a space with `acr_values=tenant:`.
5. Show users a friendly 404 page if you want, but don't send them to another tenant's space.
