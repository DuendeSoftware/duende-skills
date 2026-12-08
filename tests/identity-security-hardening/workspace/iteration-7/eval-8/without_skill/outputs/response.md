# Top three IdentityServer client hardening steps

I don't have the specific "identity-security-hardening" skill content. Based on OAuth 2.0 Security BCP (RFC 9700) and Duende's guidance, these three steps reduce client risk the most:

1. **Use authorization code + PKCE for every interactive client, and never the implicit or password grants.**
   Set `AllowedGrantTypes = GrantTypes.Code` and `RequirePkce = true` (with `AllowPlainTextPkce = false`), including for confidential clients. This stops code interception and injection, and keeps tokens out of the browser URL. For SPAs, use the BFF pattern so tokens never reach JavaScript.

2. **Register exact redirect URIs, with no wildcards.**
   List each `RedirectUris` and `PostLogoutRedirectUris` entry as a fully qualified, exact-match HTTPS URI. Wildcards and loose matching are the most common way to steal authorization codes and tokens: open redirects, subdomain takeover.

3. **Keep token lifetimes short and rotate refresh tokens. Keep clients least-privileged and their secrets strong.**
   - Access tokens of about 5 to 15 minutes (`AccessTokenLifetime`).
   - `RefreshTokenUsage = TokenUsage.OneTimeOnly`, with a bounded `AbsoluteRefreshTokenLifetime`.
   - Allow only the grant types and scopes the client needs. Don't mix `client_credentials` into user-facing clients.
   - Load secrets from secure configuration, or better, use `private_key_jwt` or mTLS. Never hard-code them.

Related measures: sender-constrained tokens (DPoP or mTLS), pushed authorization requests (PAR), and lifetimes tied to the user session with back-channel logout.
