# Static signing key from a PFX file

```csharp
using System.Security.Cryptography.X509Certificates;
using Duende.IdentityServer.Models;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

var certPassword = builder.Configuration["SigningCertificate:Password"]
    ?? throw new InvalidOperationException("SigningCertificate:Password is not configured");

var signingCert = X509CertificateLoader.LoadPkcs12FromFile(
    "/certs/signing.pfx",
    certPassword,
    X509KeyStorageFlags.EphemeralKeySet); // use MachineKeySet on Windows/IIS if needed

builder.Services.AddIdentityServer(options =>
{
    options.KeyManagement.Enabled = false;
})
    .AddSigningCredential(signingCert, SecurityAlgorithms.RsaSha256) // "RS256"
    .AddInMemoryClients(/* ... unchanged ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryIdentityResources(/* ... */);
```

appsettings.json (keep the real value in user secrets, environment variables or Key Vault, never in source control):

```json
"SigningCertificate": { "Password": "" }
```

- `X509CertificateLoader` replaces the obsolete `new X509Certificate2(path, pwd)` in .NET 9 and later.
- Turning off key management stops IdentityServer from creating keys automatically. Rotating this key is now your job: add the next key with `AddValidationKey` first, then switch it over.
