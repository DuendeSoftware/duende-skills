# Shared file system key store, 1-hour key cache, 4096-bit RSA

```csharp
// Program.cs
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    // FileSystemKeyStore on a shared mount every instance can read and write
    options.KeyManagement.KeyPath = "/mnt/shared/identity-keys";

    // Re-read the key store every hour (default is 24 hours)
    options.KeyManagement.KeyCacheDuration = TimeSpan.FromHours(1);

    // New RSA keys are 4096 bits (default 2048)
    options.KeyManagement.RsaKeySize = 4096;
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

- **Permissions.** The app's identity needs read and write access to `/mnt/shared/identity-keys` on every instance. The mount must be durable (not ephemeral container storage).
- **Data Protection must be shared too.** Keys on the share are encrypted with Data Protection (`DataProtectKeys = true`). If each instance has its own key ring, the others can't decrypt them (`Error unprotecting key with kid ...`). Configure it, for example:
  ```csharp
  builder.Services.AddDataProtection()
      .PersistKeysToFileSystem(new DirectoryInfo("/mnt/shared/dataprotection-keys"))
      .ProtectKeysWithCertificate(cert)
      .SetApplicationName("My.IdentityServer");
  ```
- **Cache.** With a 1-hour cache, rotated or deleted keys are picked up sooner, at the cost of more file reads. Rotation still relies on `PropagationTime` (14 days), which is far longer than either cache value.
- **RSA 4096** only affects **newly created** keys. Existing 2048-bit keys stay until they rotate out. Signing becomes slower (roughly 5–8×), and tokens and JWKS get a bit larger.
- A shared file system doesn't coordinate key creation between nodes. In 8.1+ that needs Duende Storage or Spaces. `InitializationDuration` helps at first start.
- Don't commit the keys folder. Back up the key files together with the Data Protection keys.
