# SAML on a multi-node / load-balanced IdentityServer

The SAML flows keep server-side state between requests. With more than one node, everything that's in memory by default has to move to a shared store.

## 1. Sign-in and logout state: shared operational store
- `ISamlSigninStateStore` holds the AuthnRequest state between `/Saml2/SSO`, the login page, and `/Saml2/SSO/Callback`. If the callback lands on another node, the state is lost and SSO fails.
- `ISamlLogoutSessionStore` tracks which SPs the user has sessions with, for SLO. The default is in-memory.

`AddOperationalStore()` registers EF Core implementations of **both**:

```csharp
builder.Services.AddIdentityServer()
    .AddEntityFrameworkConfigurationStore(o => o.ConfigureDbContext = b => b.UseSqlServer(cs)) // AddConfigurationStore() pre-8.1
    .AddOperationalStore(o => o.ConfigureDbContext = b => b.UseSqlServer(cs))
    .AddSaml();
```

You can also implement them yourself (for example with Redis), or use Duende Storage's `AddOperationalStorage()`.

## 2. Service providers: shared store, not in-memory
Use the EF configuration store or a custom `ISamlServiceProviderStore`, with `AddSamlServiceProviderStoreCache<T>()`. Back HybridCache with a distributed L2 (Redis) if you need fast cache coherence. The cache lifetime is `options.Caching.SamlServiceProviderStoreExpiration` (default 15 minutes).

## 3. Same signing certificate on every node
SAML needs an X.509 signing certificate with a private key, and it must be the same on all nodes, or SPs will reject the signatures:
- Automatic Key Management with a **shared key store** (EF operational store) and shared Data Protection, or
- the same X.509 certificate loaded from Key Vault or a cert store with `AddSigningCredential(cert)`.
Don't use `AddDeveloperSigningCredential()`.

## 4. ASP.NET Core Data Protection
Persist keys to a shared location (`PersistKeysToDbContext`/Redis/Blob) with a shared application name. Cookies, state and protected payloads must be readable on every node.

## 5. Stable Entity ID and URLs behind the proxy
The default EntityId is `{host}/Saml2`. Behind a load balancer, either:
- set `saml.EntityId = "https://idp.example.com/Saml2"` explicitly (recommended), and/or
- configure `ForwardedHeaders` (X-Forwarded-Proto/Host) so the metadata advertises the public HTTPS URLs. A wrong scheme or host breaks the Destination/Issuer checks at the SP.

```csharp
.AddSaml(saml => saml.EntityId = "https://idp.example.com/Saml2");
```

## 6. Clock sync
Run NTP on all nodes. Assertions have short lifetimes (`DefaultAssertionLifetime`, `DefaultClockSkew` 5 minutes).

## 7. SLO notes
SLO uses front-channel iframes. With a shared `ISamlLogoutSessionStore`, any node can tell every SP. Partial logout is still expected.

Sticky sessions aren't required once these are in place. Don't rely on them to work around in-memory state.
