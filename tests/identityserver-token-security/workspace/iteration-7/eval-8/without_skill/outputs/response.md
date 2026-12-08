# DPoP with Duende.AccessTokenManagement (client credentials)

## Package
```xml
<PackageReference Include="Duende.AccessTokenManagement" Version="4.*" />
```

## Generate a DPoP JWK
Use an EC P-256 key (ES256) — small and fast. RSA (PS256) also works.
```csharp
using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.IdentityModel.Tokens;

var ec = ECDsa.Create(ECCurve.NamedCurves.nistP256);
var key = new ECDsaSecurityKey(ec) { KeyId = Guid.NewGuid().ToString("N") };
var jwk = JsonWebKeyConverter.ConvertFromECDsaSecurityKey(key);
jwk.Alg = "ES256";
string dpopJwk = JsonSerializer.Serialize(jwk); // includes private "d"
```
Store this JSON in a secret store (Key Vault, user-secrets). It contains the private key; never log or commit it. Rotate it periodically (rotation means new tokens).

## Configuration
```csharp
builder.Services.AddDistributedMemoryCache(); // or Redis for multiple instances

builder.Services.AddClientCredentialsTokenManagement()
    .AddClient("api.client", client =>
    {
        client.TokenEndpoint = new Uri("https://identity.example.com/connect/token");
        client.ClientId = ClientId.Parse("dpop_client");
        client.ClientSecret = ClientSecret.Parse(builder.Configuration["DPoP:ClientSecret"]!);
        client.Scope = Scope.Parse("api1");
        client.DPoPJsonWebKey = DPoPProofKey.Parse(builder.Configuration["DPoP:Jwk"]!);
    });

builder.Services.AddHttpClient<ApiClient>(c =>
        c.BaseAddress = new Uri("https://api.example.com/"))
    .AddClientCredentialsTokenHandler(ClientCredentialsClientName.Parse("api.client"));
```
(In v3.x the properties are plain strings: `client.ClientId = "dpop_client"; client.DPoPJsonWebKey = jwkJson;`.)

## What happens
- The library creates a DPoP proof for the token request; IdentityServer returns `token_type: DPoP` with `cnf.jkt`.
- On API calls the handler sends `Authorization: DPoP <token>` and a fresh proof (with `ath`) per request.
- If the server responds with a `DPoP-Nonce` challenge, it retries automatically with the nonce.

The IdentityServer client should have `RequireDPoP = true`.
