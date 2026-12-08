# Per-domain issuer

**Yes, it's the default.** IdentityServer derives `iss` (and the discovery document's `issuer`) from the origin of the incoming request. One deployment on several hosts automatically issues per-host issuers:

```
https://a.example.com → iss = "https://a.example.com"
https://b.example.com → iss = "https://b.example.com"
```

No changes needed to your current `Program.cs`.

**What turns it off:** setting a fixed `IssuerUri`:

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.IssuerUri = "https://identity.example.com"; // pins iss for every host — disables multi-issuer
});
```

So make sure `IssuerUri` is not set (in code or config). Behind reverse proxies/load balancers, configure `ForwardedHeadersOptions` (`X-Forwarded-Host`/`X-Forwarded-Proto`) and `app.UseForwardedHeaders()` before `UseIdentityServer()`, otherwise the derived origin may be the internal host. Also, each client/API must use the authority matching the domain it talks to, because the token's `iss` must match what the validator expects.

**Is it multi-tenancy? No.** Multi-issuer only changes the `iss` value. Users, clients, grants, signing keys, sessions, and all other data are still shared across domains. A token issued on `a.example.com` is signed by the same keys, and the same users can sign in on any domain. If you need tenant isolation (separate users, clients, keys, configuration per tenant), that's your responsibility to implement (e.g. tenant-aware stores, user validation, and client config), or run separate instances.
