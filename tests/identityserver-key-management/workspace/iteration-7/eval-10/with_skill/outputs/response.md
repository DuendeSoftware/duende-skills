# Signing with a non-exportable Azure Key Vault key

IdentityServer has **no built-in HSM/KMS provider**. A custom `ISigningKeyStore` doesn't help here either: it only changes *where* automatic key management stores its own (exportable) keys. For a key that never leaves the vault, you:

1. Turn off automatic key management.
2. Register the vault key's **public** part as the signing credential. IdentityServer still needs it for JWKS, `alg`/`kid`, `at_hash`/`c_hash` and `id_token_signing_alg_values_supported`.
3. Replace `ITokenCreationService` so the JWT signature is computed by Key Vault (`CryptographyClient.SignDataAsync`).

## Packages

```xml
<PackageReference Include="Azure.Identity" Version="1.*" />
<PackageReference Include="Azure.Security.KeyVault.Keys" Version="4.*" />
```

## KeyVaultTokenCreationService.cs

```csharp
using System.Text;
using System.Text.Json;
using Azure.Security.KeyVault.Keys.Cryptography;
using Duende.IdentityServer.Configuration;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using Microsoft.IdentityModel.Tokens;

public class KeyVaultTokenCreationService(
    CryptographyClient crypto,
    TimeProvider timeProvider,
    IKeyMaterialService keys,
    IdentityServerOptions options,
    ILogger<DefaultTokenCreationService> logger)
    : DefaultTokenCreationService(timeProvider, keys, options, logger)
{
    protected override async Task<string> CreateJwtAsync(
        Token token, string payload, Dictionary<string, object> headerElements, CancellationToken ct)
    {
        var credential = await Keys.GetSigningCredentialsAsync(token.AllowedSigningAlgorithms, ct);

        headerElements.TryAdd("typ", "JWT");
        headerElements["alg"] = credential.Algorithm;
        headerElements["kid"] = credential.Key.KeyId;

        var header = Base64UrlEncoder.Encode(JsonSerializer.Serialize(headerElements));
        var body = Base64UrlEncoder.Encode(payload);
        var signingInput = $"{header}.{body}";

        // Signing happens inside Key Vault; the private key never leaves it
        var result = await crypto.SignDataAsync(
            new SignatureAlgorithm(credential.Algorithm),
            Encoding.UTF8.GetBytes(signingInput),
            ct);

        return $"{signingInput}.{Base64UrlEncoder.Encode(result.Signature)}";
    }
}
```

## Program.cs

```csharp
using Azure.Identity;
using Azure.Security.KeyVault.Keys;
using Azure.Security.KeyVault.Keys.Cryptography;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

var azureCredential = new DefaultAzureCredential();
var keyClient = new KeyClient(new Uri(builder.Configuration["KeyVault:Uri"]!), azureCredential);
KeyVaultKey kmsKey = keyClient.GetKey(builder.Configuration["KeyVault:SigningKeyName"]).Value;

// Public key only
var publicKey = new RsaSecurityKey(kmsKey.Key.ToRSA(includePrivateParameters: false))
{
    KeyId = kmsKey.Properties.Version
};

builder.Services.AddIdentityServer(o => o.KeyManagement.Enabled = false)
    .AddSigningCredential(new SigningCredentials(publicKey, SecurityAlgorithms.RsaSha256))
    .AddInMemoryClients(new List<Client>
    {
        new Client
        {
            ClientId = "web-app",
            ClientSecrets = { new Secret("secret".Sha256()) },
            AllowedGrantTypes = GrantTypes.Code,
            RedirectUris = { "https://localhost:5002/signin-oidc" },
            AllowedScopes = { "openid", "profile", "api1" }
        },
        new Client
        {
            ClientId = "machine-client",
            ClientSecrets = { new Secret("secret".Sha256()) },
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            AllowedScopes = { "api1" }
        }
    })
    .AddInMemoryApiScopes(new List<ApiScope> { new ApiScope("api1", "My API") })
    .AddInMemoryIdentityResources(new List<IdentityResource>
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    });

builder.Services.AddSingleton(new CryptographyClient(kmsKey.Id, azureCredential));
builder.Services.AddTransient<ITokenCreationService, KeyVaultTokenCreationService>();

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

Give the app's identity the Key Vault permissions **Get** and **Sign** on the key (for example the RBAC role *Key Vault Crypto User*).

## SAML: this approach doesn't cover it

SAML signing does **not** go through `ITokenCreationService`. The SAML component reads the signing credential directly and needs an **X.509 certificate with a private key**. It can't use a public-only `RsaSecurityKey`, and the KMS key can't be auto-wrapped. You have two options:

1. **Custom `ISamlSigningService`** (recommended if SAML must also stay in the vault). Implement XML signature creation that sends the canonicalized `SignedInfo` digest to `CryptographyClient.SignAsync` (RSA only, e.g. RS256 / `rsa-sha256`). Publish a certificate in IdP metadata for the vault key: create the key as a **Key Vault certificate** with a non-exportable key, so you have an X.509 cert whose public key matches.
2. **A separate SAML certificate** (also with a custom `ISamlSigningService`, or an HSM-backed `X509Certificate2` exposed via CNG/PKCS#11 that IdentityServer can use as a normal static credential). This lets SAML rotate independently.

Alternative for both protocols: if your HSM exposes the key to .NET as an `X509Certificate2`/`RSA` (CNG/PKCS#11, Managed HSM with a local provider), register it with `AddSigningCredential(cert, ...)`. Signing then happens in the HSM without export and works for OIDC **and** SAML, with no custom code.

## Caveats

- **Rotation is your job.** Create a new key version, publish its public key early with `AddValidationKey`, switch the signing credential, and keep the old key until its tokens have expired. Tell SAML SPs that use static certificates.
- **Every token costs a Key Vault call.** That adds latency, Key Vault throttling limits and an availability dependency. Load-test the token endpoint.
- Use the async override as shown. A custom `SignatureProvider` would block on synchronous calls.
- v7 differences: `IClock` instead of `TimeProvider`, no `CancellationToken`, and `GetSigningCredentialsAsync(algorithms)`.
