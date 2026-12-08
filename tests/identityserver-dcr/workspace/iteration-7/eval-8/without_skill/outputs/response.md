# Common DCR security mistakes (and how to avoid them)

1. **Leaving the endpoint open.** Mapping `/connect/dcr` without `RequireAuthorization` lets anyone create clients. Require a bearer token with a dedicated scope (e.g. `IdentityServer.Configuration`), or use initial access tokens / software statements. Only grant that scope to trusted management clients.

2. **Not restricting grant types.** Allowing registrants to request `client_credentials`, `password`, implicit or device flow can give them powerful access. Whitelist only what you need (often `authorization_code` only) in a custom validator.

3. **Weak redirect URI validation.** Accepting `http://`, wildcards, fragments, or arbitrary hosts enables code/token theft. Require absolute HTTPS URIs (allow loopback only for native apps), no fragments, and optionally restrict to allowed domains.

4. **Not enforcing PKCE.** Force `RequirePkce = true` and disallow plain PKCE regardless of what the request says.

5. **Allowing arbitrary scopes.** Clients should not be able to self-assign sensitive scopes (admin APIs, `IdentityServer.Configuration` itself!, `offline_access`). Validate requested scopes against a whitelist per caller.

6. **Trusting client-supplied metadata blindly.** `client_name`, `logo_uri`, `client_uri`, `policy_uri` show up on consent screens — phishing risk. Validate URLs and domains; consider requiring consent (`RequireConsent = true`) for DCR clients.

7. **Unvalidated software statements.** If you use software statements, verify signature, pin issuer and algorithms, check expiry, reject `alg: none`, and let statement claims override request body values.

8. **Using in-memory stores in production.** Registrations vanish on restart and aren't shared across instances. Use the EF (or other durable) `IClientConfigurationStore`, with IdentityServer reading from the same store.

9. **Mishandling secrets.** Store secrets hashed only; return the plaintext once; set a secret lifetime/expiration; prefer `private_key_jwt` for confidential clients where possible. Don't log request/response bodies containing secrets.

10. **Overly long token lifetimes / refresh tokens by default.** Set conservative defaults on created clients (`AccessTokenLifetime`, `AllowOfflineAccess = false` unless needed, sliding refresh limits).

11. **No rate limiting or quotas.** An authorized-but-compromised caller can mass-register clients. Apply ASP.NET Core rate limiting to the endpoint and cap clients per caller; track which caller created each client (store the `sub`/`client_id` as a client property).

12. **Missing audit and lifecycle management.** Log every registration, and have a process to review, disable, and delete stale dynamically registered clients.

13. **Weak token validation on the DCR host.** Set `Authority` correctly, validate audience (use an ApiResource), require `at+jwt` type, and use `MapInboundClaims = false` so scope checks actually match.

14. **Separate host without HTTPS / shared DB hardening.** When DCR runs separately, ensure TLS, least-privilege DB credentials, and that it's not exposed beyond intended networks.

## Example hardened setup

```csharp
builder.Services.AddIdentityServerConfiguration()
    .AddClientConfigurationStore();                 // durable EF store
builder.Services.AddTransient<IDynamicClientRegistrationValidator, StrictDcrValidator>(); // grant types, HTTPS redirects, PKCE, scope whitelist

builder.Services.AddRateLimiter(o => o.AddFixedWindowLimiter("dcr", w =>
{
    w.PermitLimit = 10; w.Window = TimeSpan.FromMinutes(1);
}));

app.UseRateLimiter();
app.MapDynamicClientRegistration()
   .RequireAuthorization("dcr")   // JWT + scope IdentityServer.Configuration
   .RequireRateLimiting("dcr");
```
