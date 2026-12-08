# DPoP for `dpop_client` (client credentials + shared secret, 2-minute clock skew)

## What DPoP does

By default, access tokens are **bearer tokens**: whoever holds the token can use it. If it leaks from logs, a proxy or a compromised downstream service, an attacker can replay it.

**DPoP (Demonstrating Proof-of-Possession, RFC 9449)** makes the token **sender-constrained**:

1. The client creates an asymmetric key pair (a JWK, for example RSA/PS256 or EC/ES256).
2. At the token endpoint it sends a **DPoP proof**: a JWT (`typ: dpop+jwt`) signed with the private key, with the public key in the header, plus `htm` (HTTP method), `htu` (URL), `iat` and `jti`.
3. IdentityServer puts the key's thumbprint in the access token's confirmation claim: `"cnf": { "jkt": "<SHA-256 JWK thumbprint>" }`, and returns `token_type: DPoP`.
4. On every API call the client sends `Authorization: DPoP <token>` together with a new proof in the `DPoP` header. The API checks that the proof is signed by the key whose thumbprint is in `cnf`, and that it matches the request's method and URL, is fresh, and hasn't been used before (replay detection with `jti`, optionally a server nonce).

A stolen token is useless without the private key. DPoP works at the application layer (HTTP headers), so you don't need TLS client certificates, unlike mTLS.

DPoP is **separate from client authentication**. `dpop_client` still authenticates with its shared secret; DPoP only binds the token to a key.

Requirements: IdentityServer ≥ 6.3, **Standard or Advanced** edition (or legacy Enterprise). You're on 8.0, so that's fine.

## Client configuration

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;

public static IEnumerable<Client> Clients =>
[
    // ...existing clients...
    new Client
    {
        ClientId = "dpop_client",
        AllowedGrantTypes = GrantTypes.ClientCredentials,
        ClientSecrets = { new Secret("dpop_secret".Sha256()) },
        AllowedScopes = { "api1" },

        // Reject token requests that don't carry a DPoP proof
        RequireDPoP = true,

        // Proof expiration is validated using the proof's iat claim (default)
        DPoPValidationMode = DPoPTokenExpirationValidationMode.Iat,

        // Allowed clock difference when validating the proof (default is 5 minutes)
        DPoPClockSkew = TimeSpan.FromMinutes(2)
    }
];
```

Notes:
- `RequireDPoP = true` makes IdentityServer reject token requests from this client that don't include a valid `DPoP` header. Without it, DPoP is used opportunistically, only when the client sends a proof.
- `DPoPClockSkew` (default 5 min) is the tolerance applied to `iat` (or to the nonce) when IdentityServer validates proof expiration. Setting it to 2 minutes makes the replay window smaller.
- To use server-issued nonces instead of the client's clock, set `DPoPValidationMode = DPoPTokenExpirationValidationMode.Nonce` (or `IatAndNonce`).
- Program.cs doesn't need to change. `AddIdentityServer()` supports DPoP out of the box.

## Client side (for completeness)

Use `Duende.AccessTokenManagement`, which creates the proofs for you:

```csharp
builder.Services.AddClientCredentialsTokenManagement()
    .AddClient("dpop_client", client =>
    {
        client.TokenEndpoint = "https://identity.example.com/connect/token";
        client.ClientId = "dpop_client";
        client.ClientSecret = "dpop_secret";
        client.Scope = "api1";
        client.DPoPJsonWebKey = jwkJson; // private JWK, keep it secret
    });
```

Create the key:

```csharp
var rsaKey = new RsaSecurityKey(RSA.Create(2048));
var jwk = JsonWebKeyConverter.ConvertFromSecurityKey(rsaKey);
jwk.Alg = "PS256";
var jwkJson = JsonSerializer.Serialize(jwk);
```

The API must also validate DPoP: use `Duende.AspNetCore.Authentication.JwtBearer` with `ConfigureDPoPTokensForScheme(...)` and register a keyed HybridCache for replay detection.
