# Top three IdentityServer client hardening steps

## 1. Require PKCE on every authorization code client
PKCE stops authorization code interception and injection. `RequirePkce = true` is the default in Duende IdentityServer. **Never set it to false**, whether the client is public or confidential. For public clients (SPAs, native apps) it's the only protection, because they can't keep a secret.

```csharp
new Client
{
    ClientId = "web.app",
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true   // DO NOT set to false
}
```

## 2. Restrict grant types: no implicit flow, least grant per client
Every enabled grant type adds attack surface. RFC 9700 deprecates implicit flow (tokens in URL fragments leak via history and referrers). Give each client only the grants it needs; don't mix user and M2M flows (`CodeAndClientCredentials`).

```csharp
// Interactive: code only
AllowedGrantTypes = GrantTypes.Code;
// Machine-to-machine: client credentials only, no refresh tokens
AllowedGrantTypes = GrantTypes.ClientCredentials;
// ❌ GrantTypes.Implicit, ❌ GrantTypes.CodeAndClientCredentials
```

## 3. Strict, exact-match redirect URIs (no wildcards)
Wildcard redirect URIs turn your server into an open redirector; an attacker can steer authorization codes to a host they control. Register fully qualified URIs that must match exactly. For real multi-tenant needs, implement `IRedirectUriValidator` against a trusted allow-list.

```csharp
RedirectUris = { "https://app.example.com/signin-oidc" };         // ✅
// RedirectUris = { "https://*.example.com/signin-oidc" };        // ❌
```

These three are the core client principles of the skill (PKCE non-negotiable, strict redirect URI matching, grant types restricted per client). They also map to "Required" rows in its Production Security Checklist. Next in line:
- **Short token lifetimes and refresh token rotation:** `AccessTokenLifetime` ≤ 300 s, `RefreshTokenUsage = OneTimeOnly`.
- **Better client authentication:** secrets from a vault, not code; `private_key_jwt` or mTLS for sensitive clients.
