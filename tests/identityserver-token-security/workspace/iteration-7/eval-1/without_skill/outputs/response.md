# Enabling DPoP for `dpop_client`

## What DPoP does
DPoP (Demonstrating Proof-of-Possession, RFC 9449) binds an access token to a key pair the client owns. On every token request and API call, the client sends a `DPoP` header holding a short-lived JWT (the "proof"). The proof is signed with the client's private key, carries the public key (`jwk` header), the HTTP method (`htm`), the URL (`htu`), a unique `jti`, and `iat`. IdentityServer puts the key's thumbprint into the access token's `cnf.jkt` claim and returns `token_type: DPoP`. The API then checks that every request comes with a proof signed by that same key. A stolen token is useless without the private key.

## Client configuration

```csharp
new Duende.IdentityServer.Models.Client
{
    ClientId = "dpop_client",
    AllowedGrantTypes = Duende.IdentityServer.Models.GrantTypes.ClientCredentials,
    ClientSecrets = { new Duende.IdentityServer.Models.Secret("dpop_secret".Sha256()) },
    AllowedScopes = { "api1" },

    // Require DPoP-bound tokens; plain bearer token requests are rejected
    RequireDPoP = true,

    // Allowed clock skew for the proof's iat
    DPoPClockSkew = TimeSpan.FromMinutes(2),

    // Optional: validate iat (default) or require a server nonce
    DPoPValidationMode = DPoPTokenExpirationValidationMode.Iat
}
```

Add it to `Config.Clients` in `Program.cs`. You can also set server-wide defaults:

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.DPoP.ProofTokenValidityDuration = TimeSpan.FromMinutes(1);
    options.DPoP.ServerClockSkew = TimeSpan.FromMinutes(2);
})
```

## Notes
- The client must create a key pair (EC P-256/ES256 recommended), and send a DPoP proof to `/connect/token`; `Duende.AccessTokenManagement` does this automatically when you set a DPoP JWK.
- The API must also validate DPoP proofs (e.g. using the Duende DPoP API validation package); otherwise the binding is not enforced.
- Clock skew of 2 minutes is tolerant of drift but widens the replay window, so use replay detection (the server caches `jti`s).
