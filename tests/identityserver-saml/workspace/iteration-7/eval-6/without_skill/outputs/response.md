# SAML on multiple IdentityServer nodes behind a load balancer

Every node must produce identical output and share state. Configure the following:

1. **One signing certificate on all nodes.** Load the same X.509 certificate from Key Vault or the certificate store on every node. Don't use developer credentials or per-node keys. SPs pin the certificate from your metadata.
2. **Data Protection key ring shared:**
   ```csharp
   builder.Services.AddDataProtection()
       .SetApplicationName("IdentityServer")
       .PersistKeysToDbContext<DpKeysContext>()   // or Redis / Azure Blob
       .ProtectKeysWithCertificate(dpCert);
   ```
   Cookies, the SAML request/state that is protected between steps, and the logout state all depend on these keys.
3. **Operational store shared.** Use the EF operational store or Redis for grants, plus server-side sessions (`AddServerSideSessions()`), so SAML session participants (for SLO) and replay/`InResponseTo` tracking are visible on every node.
4. **Distributed cache** (Redis) for any caching and for one-time-use or replay detection of AuthnRequest IDs:
   ```csharp
   builder.Services.AddStackExchangeRedisCache(o => o.Configuration = "...");
   ```
5. **Stable public origin.** Set `options.IssuerUri` (or forwarded headers) so the entity ID, metadata URLs, SSO/SLO endpoints and the `Destination` attributes all show the public host, not the node's internal address:
   ```csharp
   builder.Services.Configure<ForwardedHeadersOptions>(o =>
   {
       o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto | ForwardedHeaders.XForwardedHost;
       o.KnownNetworks.Clear(); o.KnownProxies.Clear(); // restrict to your LB in reality
   });
   app.UseForwardedHeaders();
   ```
   A wrong scheme or host breaks the `Destination` and `Recipient` checks at SPs.
6. **SP configuration from a shared database store** (not in-memory per node), with short cache lifetimes or cache invalidation.
7. **Clock sync (NTP).** Assertion `NotBefore`/`NotOnOrAfter` values are time-sensitive. Keep a small clock-skew tolerance.
8. **Sticky sessions are optional**, not a substitute. Even with affinity, shared keys and stores are needed for failover.
9. **SameSite cookies:** SAML POST binding is a cross-site POST, so session cookies must use `SameSite=None; Secure`, and TLS must be in place end to end, or at least as seen by the app (forwarded proto).
10. **License:** make sure your Enterprise license covers the deployment.
