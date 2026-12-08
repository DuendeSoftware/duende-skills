# Per-domain issuer in IdentityServer

**Yes, by default.** When `IdentityServerOptions.IssuerUri` is not set, IdentityServer infers the issuer from the incoming request (scheme + host + path base). A request to `https://login.contoso.com` produces discovery and tokens with `iss = https://login.contoso.com`; a request to `https://id.fabrikam.com` gets `iss = https://id.fabrikam.com`.

**What turns it off:**
- Setting a fixed `IssuerUri`:
  ```csharp
  builder.Services.AddIdentityServer(options =>
  {
      options.IssuerUri = "https://identity.example.com"; // every token now has this issuer
  });
  ```
- Proxies/load balancers rewriting the host: if you don't forward `X-Forwarded-Host`/`X-Forwarded-Proto` (with `UseForwardedHeaders` configured), IdentityServer sees the internal host and every token gets that issuer instead.
- `LowerCaseIssuerUri` (default `true`) just lowercases it — doesn't disable inference.

Things to be aware of:
- Each API/client must trust the issuer it receives (configure `ValidIssuers` or the matching authority per domain). A token issued on domain A won't validate where only domain B is expected.
- Cookies are per-domain, so SSO sessions don't span domains.
- Signing keys, clients, users and stores are all shared.

**Is this multi-tenancy? No.** It's one IdentityServer instance with a single configuration answering under several host names — only the issuer value changes. Real multi-tenancy means per-tenant isolation: separate clients/resources, users, signing keys, branding, policies, and data stores, typically selected by host/path and resolved via custom stores/services (or separate deployments). Dynamic issuers can be a building block for multi-tenancy, but on their own they provide no isolation.
