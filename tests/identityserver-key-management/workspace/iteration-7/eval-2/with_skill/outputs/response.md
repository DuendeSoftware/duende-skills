# Static signing key from a PFX on disk (RS256), automatic key management off

## appsettings.json

Add the password setting. In production, supply the real value from a secret store or environment variable (`SigningCertificate__Password`), not the committed file.

```json
{
  "Logging": {
    "LogLevel": {
      "Default": "Information",
      "Microsoft.AspNetCore": "Warning"
    }
  },
  "AllowedHosts": "*",
  "ConnectionStrings": {
    "DefaultConnection": "Server=localhost;Database=IdentityServer;Trusted_Connection=True;TrustServerCertificate=True"
  },
  "SigningCertificate": {
    "Path": "/certs/signing.pfx",
    "Password": ""
  }
}
```

## Program.cs

```csharp
using System.Security.Cryptography.X509Certificates;
using Duende.IdentityServer.Models;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

var certPath = builder.Configuration["SigningCertificate:Path"] ?? "/certs/signing.pfx";
var certPassword = builder.Configuration["SigningCertificate:Password"]
    ?? throw new InvalidOperationException("SigningCertificate:Password is not configured.");

var signingCertificate = X509CertificateLoader.LoadPkcs12(
    File.ReadAllBytes(certPath),
    certPassword);

if (!signingCertificate.HasPrivateKey)
{
    throw new InvalidOperationException("The signing certificate must contain a private key.");
}

builder.Services.AddIdentityServer(options =>
{
    // Turn off automatic key management
    options.KeyManagement.Enabled = false;
})
    .AddSigningCredential(signingCertificate, SecurityAlgorithms.RsaSha256) // RS256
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

- `X509CertificateLoader.LoadPkcs12` is the .NET 9+ API that replaces the obsolete `new X509Certificate2(path, password)` constructor.
- The certificate must contain an RSA private key for RS256.
- IdentityServer doesn't check certificate expiry. An expired certificate still signs. When to rotate is your decision.
- With static keys, rotation is your job. Use the three-phase approach:
  1. Publish the new key with `AddValidationKey`.
  2. After caches refresh (about 24 hours), sign with the new key and keep the old one as a validation key.
  3. After old tokens expire, remove the old key.
- Every instance must load the same PFX. Protect `/certs` with tight file permissions.
- This certificate (an X.509 certificate with a private key) also works for SAML if you enable it later.
