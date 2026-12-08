# Local API + DPoP, and the 8.0.11 introspection 401

## Does the local API handler validate DPoP?
Yes. In recent Duende IdentityServer versions the local API authentication handler (`AddLocalApiAuthentication` / `LocalApiAuthenticationHandler`) understands DPoP:
- It accepts `Authorization: DPoP <token>` as well as `Bearer`.
- For DPoP-bound tokens (token has a `cnf` claim with `jkt`), it requires a valid `DPoP` proof header and validates signature, `htm`/`htu`, `iat`, `ath`, thumbprint match against `cnf.jkt`, and replay (`jti`).
- A DPoP-bound token sent as plain `Bearer` is rejected (otherwise binding is pointless).
- You can control behavior via the options, e.g.:

```csharp
builder.Services.AddLocalApiAuthentication(); 
// or
builder.Services.AddAuthentication()
    .AddLocalApi(options =>
    {
        options.ExpectedScope = IdentityServerConstants.LocalApi.ScopeName;
        options.TokenMode = LocalApiTokenMode.DPoPAndBearer; // or DPoPOnly / BearerOnly
    });
```

### Request constraints
- Exactly one `DPoP` proof header per request; multiple proofs or a missing proof for a DPoP token → 401.
- Only one `Authorization` header and one token; don't also send the token in query/form.
- `htu` must match the externally visible URL (scheme/host/path, no query/fragment) — behind a reverse proxy configure `ForwardedHeaders` / `UseForwardedHeaders` before IdentityServer, or `htu` validation fails.
- `htm` must match the HTTP method; `ath` must be the SHA-256 hash of the exact access token.
- Proof must be fresh (`iat` within the allowed window) and `jti` unused; nonce may be required if configured (server returns `DPoP-Nonce` with `use_dpop_nonce`).
- Failures return 401 with `WWW-Authenticate: DPoP error="invalid_dpop_proof"`/`invalid_token`.

## Why a secretless client now gets 401 on introspection after 8.0.11
The introspection endpoint is for protected resources (API resources with secrets) and, optionally, confidential clients. A security hardening in the 8.0.x patch line stopped allowing callers that authenticate without a credential (public clients / clients with `RequireClientSecret = false`) to use the introspection endpoint — previously a client could be "authenticated" with just its `client_id`, which allowed anyone knowing the id to introspect tokens. Now the caller must present a real credential (shared secret, private_key_jwt, or mTLS), otherwise the endpoint returns 401 `invalid_client`.

Fix:
- Call introspection as the **API resource** (`ApiResource` name + `ApiSecrets`), which is the intended pattern, or
- Give the client a secret/credential (`RequireClientSecret = true`, `ClientSecrets = {...}`) and use it in the introspection request.

Don't try to re-enable secretless introspection; it lets anyone holding a client id probe tokens.
