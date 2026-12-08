# Rotating a static signing key

With static keys, IdentityServer only rotates when you tell it to. Clients and APIs cache the discovery/JWKS document (often for 24 hours, the default in `Microsoft.IdentityModel` `ConfigurationManager`). So you must publish a key **before** you sign with it, and keep publishing the old key **after** you stop signing with it.

## The three phases

### Phase 1: Announce the new key (no signing yet)
Add the new key as a **validation key** only. It appears in `jwks_uri`, but tokens are still signed with the old key.

```csharp
builder.Services.AddIdentityServer()
    .AddSigningCredential(oldKey, SecurityAlgorithms.RsaSha256)   // still signs
    .AddValidationKey(newKey);                                      // published only
```

Wait at least as long as the longest JWKS cache in your system, plus a margin. In practice that is 24 to 48 hours, or longer if some clients cache more aggressively. After that, every relying party has fetched the new key.

### Phase 2: Switch signing to the new key
Promote the new key to signing credential. Keep the old one as a validation key.

```csharp
builder.Services.AddIdentityServer()
    .AddSigningCredential(newKey, SecurityAlgorithms.RsaSha256)
    .AddValidationKey(oldKey);
```

Deploy this to **all** instances at the same time. Use a feature flag or config switch so nodes don't disagree for long. Tokens signed with the old key are still valid, and APIs can validate both.

### Phase 3: Retire the old key
Wait at least the **longest lifetime of any token signed with the old key**: access tokens, ID tokens, and anything signed and long-lived such as JWT client assertions or logout tokens. Also allow for JWKS caching. Then remove the old validation key.

```csharp
builder.Services.AddIdentityServer()
    .AddSigningCredential(newKey, SecurityAlgorithms.RsaSha256);
```

## The overlap requirement

There are two windows of overlap:

| Window | Must be at least | Why |
|---|---|---|
| Announce → sign | Max JWKS / discovery cache duration of every relying party | Otherwise APIs get tokens with an unknown `kid`. If they don't refresh on a missing `kid`, validation fails (IDX10503 / IDX10501). |
| Stop signing → remove | Max token lifetime + cache duration | Otherwise tokens that are still valid but signed with the old key fail validation. |

If you skip phase 1 and switch straight to the new key, there is an outage until caches refresh.

## Practical tips

- Give every key a unique, stable `kid`. Set `KeyId` on the `RsaSecurityKey` or `X509SecurityKey`, or use a certificate whose thumbprint becomes the kid.
- Store keys in a secret store, such as Azure Key Vault, AWS KMS/Secrets Manager or a certificate store. Don't keep them in source control or appsettings.
- Make the key set configuration-driven, for example a list of `{ path, isSigning }`. Rotation then becomes a config change, not a code change.
- Keep the algorithm the same unless you are deliberately migrating. If you change it, also announce it in `AllowedSigningAlgorithms` and the APIs' accepted algorithms.
- Reference tokens and refresh tokens are not affected, because they are not signed JWTs. Signed artifacts are.
- Consider automatic key management (Duende IdentityServer Business edition and up). It does this announce, sign, retire cycle for you, with `PropagationTime` and `RetentionDuration`.
- After each phase, check `/.well-known/openid-configuration/jwks` and validate a freshly issued token at a downstream API.
