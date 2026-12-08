# DPoP for client credentials, with a persistent key

DPoP binds each access token to your private key, so a stolen token can't be replayed without the key. Load the JWK from **stable storage**: configuration backed by Key Vault, user-secrets or environment variables.

Never generate the key at startup with `RSA.Create()`. A new key on every restart makes previously issued DPoP-bound tokens unusable and causes 401s.

## Generate the key once (offline) and store it

```csharp
var rsaKey = new RsaSecurityKey(RSA.Create(2048));
var jwk = JsonWebKeyConverter.ConvertFromSecurityKey(rsaKey);
jwk.Alg = "PS256";
Console.WriteLine(JsonSerializer.Serialize(jwk)); // put this in Key Vault as DPoP:JsonWebKey
```

## Program.cs

```csharp
using Duende.AccessTokenManagement;

var builder = WebApplication.CreateBuilder(args);

var dpopJwk = builder.Configuration["DPoP:JsonWebKey"]
    ?? throw new InvalidOperationException("DPoP:JsonWebKey is not configured");

builder.Services.AddClientCredentialsTokenManagement()
    .AddClient(ClientCredentialsClientName.Parse("invoice.client"), client =>
    {
        client.TokenEndpoint = new Uri("https://sts.example.com/connect/token");
        client.ClientId = ClientId.Parse(builder.Configuration["IdentityServer:ClientId"]!);
        client.ClientSecret = ClientSecret.Parse(builder.Configuration["IdentityServer:ClientSecret"]!);
        client.Scope = Scope.Parse("invoice");
        client.DPoPJsonWebKey = DPoPProofKey.Parse(dpopJwk); // stable key from config
    });

// The DPoP proof is created per request. The resiliency handler retries on a DPoP nonce challenge or 401.
builder.Services.AddClientCredentialsHttpClient(
    "invoices",
    ClientCredentialsClientName.Parse("invoice.client"),
    client => client.BaseAddress = new Uri(builder.Configuration["Apis:InvoiceApi"]!));

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World");

app.MapGet("/call-api", async (IHttpClientFactory httpClientFactory, CancellationToken ct) =>
{
    var client = httpClientFactory.CreateClient("invoices");
    var response = await client.GetAsync("", ct);
    return response.IsSuccessStatusCode
        ? Results.Ok(await response.Content.ReadAsStringAsync(ct))
        : Results.StatusCode((int)response.StatusCode);
});

app.Run();
```

The library then:
- sends a DPoP proof on the token request and gets a DPoP-bound token
- sends `Authorization: DPoP <token>` and a fresh `DPoP` proof header on every API call
- handles server nonces

## Rotating keys at runtime
If you need to rotate keys without restarting, implement `IDPoPKeyStore` (for example, backed by Key Vault) and register it:

```csharp
services.AddSingleton<IDPoPKeyStore, KeyVaultDPoPKeyStore>();
```

## Notes
- Supported key types: RSA (RS/PS) or EC (ES).
- With multiple instances, all of them must share the same key, because tokens in the shared cache are bound to it.
- The API must accept DPoP tokens, and the IdentityServer client can require DPoP.
- `AddClientCredentialsHttpClient` already includes resiliency. If you use `AddClientCredentialsTokenHandler`, add `.AddDefaultAccessTokenResiliency()`.
