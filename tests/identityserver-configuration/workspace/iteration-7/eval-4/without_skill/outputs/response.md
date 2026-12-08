# Automatic key management for a load-balanced production deployment

```csharp
using Duende.IdentityServer.Models;
using Microsoft.AspNetCore.DataProtection;

var builder = WebApplication.CreateBuilder(args);

// Data Protection is shared by all instances; it protects the signing keys at rest
builder.Services.AddDataProtection()
    .SetApplicationName("IdentityServer")
    .PersistKeysToFileSystem(new DirectoryInfo("/mnt/shared/identity-keys/dataprotection"));
    // .ProtectKeysWithCertificate(cert)  // recommended: encrypt the DP key ring as well

builder.Services.AddIdentityServer(options =>
    {
        options.KeyManagement.Enabled = true;
        options.KeyManagement.RotationInterval = TimeSpan.FromDays(60);
        options.KeyManagement.PropagationTime = TimeSpan.FromDays(7);
        options.KeyManagement.RetentionDuration = TimeSpan.FromDays(21);
        options.KeyManagement.DataProtectKeys = true;

        // shared file-system key store
        options.KeyManagement.KeyPath = "/mnt/shared/identity-keys";
    })
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();

app.UseForwardedHeaders(); // behind the LB, configure ForwardedHeadersOptions for the proxy
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

## Explanation
- **RotationInterval = 60 days:** a new signing key becomes active every 60 days.
- **PropagationTime = 7 days:** a new key is published in the JWKS 7 days before it starts signing, so APIs and clients can cache it.
- **RetentionDuration = 21 days:** a retired key stays in discovery for 21 days, so tokens signed with it can still be validated.
- **DataProtectKeys = true:** keys are encrypted with ASP.NET Core Data Protection before they are written to disk.
- **KeyPath:** the file-system key store directory. Every instance must see the same path. Alternatively use `.AddSigningKeyStore<T>()` or the EF operational store.

## Load balancer requirements
- **Shared Data Protection key ring with the same application name** on every instance. Otherwise one instance cannot decrypt keys another created (and cookies and state break too).
- Make sure the share is reliable and that write permissions are limited to the IdentityServer service account.
- Set a fixed `IssuerUri`, or handle forwarded headers, so all instances report the same issuer.
- Automatic key management requires a Business or Enterprise license.
