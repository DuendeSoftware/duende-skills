# Client-side DPoP with Duende.AccessTokenManagement (client credentials)

## Package

```bash
dotnet add package Duende.AccessTokenManagement
```

## Generate a DPoP JWK

DPoP needs an **asymmetric** key, serialized as a JWK **including the private key**. RSA with PS256 or EC P-256 with ES256 are good choices.

```csharp
using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.IdentityModel.Tokens;

// RSA / PS256
var rsaKey = new RsaSecurityKey(RSA.Create(2048));
var jsonWebKey = JsonWebKeyConverter.ConvertFromSecurityKey(rsaKey);
jsonWebKey.Alg = "PS256";
string jwk = JsonSerializer.Serialize(jsonWebKey);

// Alternative: EC P-256 / ES256 (smaller proofs)
// var ecKey = new ECDsaSecurityKey(ECDsa.Create(ECCurve.NamedCurves.nistP256));
// var ecJwk = JsonWebKeyConverter.ConvertFromECDsaSecurityKey(ecKey);
// ecJwk.Alg = "ES256";
```

Run this once and store the result as a **secret** (Azure Key Vault, user-secrets, environment variable). Don't create a new key on every startup if tokens are cached across restarts or in a distributed cache. If the key is lost, the tokens bound to it can't be used. If it leaks, DPoP no longer protects you.

## Program.cs

```csharp
using Duende.AccessTokenManagement;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddClientCredentialsTokenManagement()
    .AddClient("dpop_client", client =>
    {
        client.TokenEndpoint = new Uri("https://identity.example.com/connect/token"); // string in older versions
        client.ClientId = ClientId.Parse("dpop_client");          // plain strings in AccessTokenManagement 3.x
        client.ClientSecret = ClientSecret.Parse(builder.Configuration["DPoP:ClientSecret"]!);
        client.Scope = Scope.Parse("api1");

        // Enables DPoP: proof tokens are created for the token request and API calls
        client.DPoPJsonWebKey = DPoPProofKey.Parse(builder.Configuration["DPoP:Jwk"]!); // plain string in 3.x
    });

// HttpClient that automatically attaches "Authorization: DPoP <token>" + DPoP proof header
builder.Services.AddHttpClient<ApiClient>(http =>
    {
        http.BaseAddress = new Uri("https://api.example.com/");
    })
    .AddClientCredentialsTokenHandler(ClientCredentialsClientName.Parse("dpop_client"));

var app = builder.Build();
app.Run();
```

(In Duende.AccessTokenManagement 3.x, the same settings take plain strings, e.g. `client.TokenEndpoint = "https://identity.example.com/connect/token"; client.DPoPJsonWebKey = jwk;`.)

## What the library does for you

- Adds a `DPoP` proof header (`htm`, `htu`, `iat`, `jti`, public JWK) to the token request. IdentityServer binds the token with `cnf.jkt` and returns `token_type=DPoP`.
- On every API call through the handler, it sends `Authorization: DPoP <access_token>` plus a fresh proof that includes `ath` (the hash of the access token).
- Handles `use_dpop_nonce`: when the server or API answers with a `DPoP-Nonce` header, it retries with the nonce in the proof.
- Caches tokens per client.

## Server side reminders

- On the IdentityServer client: `RequireDPoP = true` to enforce DPoP (Standard/Advanced edition, IdentityServer ≥ 6.3). Client authentication with a shared secret is separate from DPoP.
- On the API: `Duende.AspNetCore.Authentication.JwtBearer` with `ConfigureDPoPTokensForScheme(...)` and a keyed HybridCache for replay detection.
