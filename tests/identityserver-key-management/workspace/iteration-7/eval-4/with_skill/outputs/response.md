# Multiple signing algorithms: RS256 (X.509) default, ES256 secondary, `mobile-app` on ES256

The **first** algorithm in `SigningAlgorithms` is the default. Automatic key management creates and rotates a separate key for each algorithm, and all of them are published in JWKS.

```csharp
// Program.cs
using Duende.IdentityServer.Models;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    options.KeyManagement.SigningAlgorithms = new[]
    {
        // Default: RS256 wrapped in a self-signed X.509 certificate (x5c/x5t in JWKS)
        new SigningAlgorithmOptions(SecurityAlgorithms.RsaSha256) { UseX509Certificate = true },

        // Secondary: ES256 (ECDSA P-256). Don't set UseX509Certificate for EC keys.
        new SigningAlgorithmOptions(SecurityAlgorithms.EcdsaSha256)
    };
})
    .AddInMemoryClients(new List<Client>
    {
        new Client
        {
            ClientId = "web-app",
            ClientSecrets = { new Secret("secret".Sha256()) },
            AllowedGrantTypes = GrantTypes.Code,
            RedirectUris = { "https://localhost:5002/signin-oidc" },
            AllowedScopes = { "openid", "profile", "api1" }
            // Uses the default (RS256)
        },
        new Client
        {
            ClientId = "machine-client",
            ClientSecrets = { new Secret("secret".Sha256()) },
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            AllowedScopes = { "api1" }
        },
        new Client
        {
            ClientId = "mobile-app",
            RequireClientSecret = false,           // public native client
            AllowedGrantTypes = GrantTypes.Code,   // + PKCE (required by default)
            RedirectUris = { "com.example.mobile:/oauthredirect" },
            AllowedScopes = { "openid", "profile", "api1" },
            AllowOfflineAccess = true,

            // Identity tokens for this client are signed with ES256
            AllowedIdentityTokenSigningAlgorithms = { SecurityAlgorithms.EcdsaSha256 }
        }
    })
    .AddInMemoryApiScopes(new List<ApiScope>
    {
        new ApiScope("api1", "My API")
    })
    .AddInMemoryIdentityResources(new List<IdentityResource>
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    });

var app = builder.Build();

app.UseIdentityServer();

app.MapGet("/", () => "IdentityServer is running");

app.Run();
```

## Notes

- `AllowedIdentityTokenSigningAlgorithms` only affects **identity tokens**. Access tokens are chosen by `AllowedAccessTokenSigningAlgorithms` on the `ApiResource`. Without that, they use the default (RS256). To sign access tokens for an API with ES256, define an `ApiResource` with `AllowedAccessTokenSigningAlgorithms = { SecurityAlgorithms.EcdsaSha256 }`.
- Any algorithm you request for a client or resource must be in `SigningAlgorithms`. Otherwise IdentityServer can't find a key.
- Discovery lists both algorithms in `id_token_signing_alg_values_supported`, and JWKS has an RSA key (with `x5c`) and an EC key.
- The mobile app's OIDC library must support ES256 validation (most do).
- If you enable SAML: SAML signing supports **RSA only**, so it uses the RS256 key. X.509 wrapping isn't supported for ES keys.
