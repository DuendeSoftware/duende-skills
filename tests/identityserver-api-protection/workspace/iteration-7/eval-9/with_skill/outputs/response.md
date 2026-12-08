# Local API + DPoP, and the 8.0.11 introspection 401

## 1. Does `AddLocalApiAuthentication` validate DPoP?

Yes (IdentityServer v8.0+). The local API authentication handler (`IdentityServerAccessToken` scheme) automatically validates the DPoP proof when a client presents a DPoP-bound access token: it checks the proof JWT and that its key matches the token's `cnf.jkt` binding, along with method/URL binding. No extra `ConfigureDPoPTokensForScheme` call is needed for the local API.

**Request constraint:** the request must carry **exactly one** `DPoP` header. If multiple `DPoP` headers are present, the handler rejects the request with an `invalid_dpop_proof` error. Also the client must still request the `IdentityServerApi` scope and the endpoint should use `IdentityServerConstants.LocalApi.PolicyName`.

```csharp
builder.Services.AddLocalApiAuthentication();

app.MapGet("/local-api/data", () => Results.Ok())
   .RequireAuthorization(IdentityServerConstants.LocalApi.PolicyName);
```

Client side: send `Authorization: DPoP <token>` plus a single fresh `DPoP: <proof>` header per request (new proof each time, `htm`/`htu` matching, `ath` hash of the token).

## 2. Why the secretless client now gets 401 at introspection

Starting with **8.0.11**, IdentityServer enforces caller authentication on the introspection endpoint: a **client** configured with `RequireClientSecret = false` (or an implicit-only client) calling introspection is rejected with **401**, even if the request would otherwise be valid. Before 8.0.11 such clients were accepted with the credential check effectively skipped — that was a security gap that got closed.

### Fix options

- Prefer having the **API resource** introspect (it's the token's audience):
  ```csharp
  new ApiResource("api1") { ApiSecrets = { new Secret("api1_secret".Sha256()) }, Scopes = { "api1.read" } };
  ```
  and in the API: `AddOAuth2Introspection(o => { o.ClientId = "api1"; o.ClientSecret = "..."; })`.
- Or give the calling client real credentials: `RequireClientSecret = true` with a `ClientSecret`, or `private_key_jwt` (note: 8.1+ `MaxPrivateKeyJwtLifetime` applies to assertions, and audience is validated strictly).

Don't try to restore the old behavior — unauthenticated introspection lets anyone probe tokens.
