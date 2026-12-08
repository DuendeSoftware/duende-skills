# Automatic key management behind a load balancer

## Program.cs

```csharp
using Microsoft.AspNetCore.DataProtection;

var builder = WebApplication.CreateBuilder(args);

// All instances MUST share the Data Protection key ring and application name,
// otherwise one node can't decrypt signing keys written by another.
builder.Services.AddDataProtection()
    .SetApplicationName("identityserver")
    .PersistKeysToFileSystem(new DirectoryInfo("/mnt/shared/identity-keys/dataprotection"));
    // + .ProtectKeysWithCertificate(...) / Azure Key Vault in production

builder.Services.AddIdentityServer(options =>
{
    options.KeyManagement.Enabled = true; // default

    options.KeyManagement.RotationInterval  = TimeSpan.FromDays(60); // new key every 60 days
    options.KeyManagement.PropagationTime   = TimeSpan.FromDays(7);  // announced 7 days before use
    options.KeyManagement.RetentionDuration = TimeSpan.FromDays(21); // kept 21 days after retirement
    options.KeyManagement.DeleteRetiredKeys = true;

    // Encrypt signing keys at rest via ASP.NET Core Data Protection (default true)
    options.KeyManagement.DataProtectKeys = true;

    // Shared storage for all instances
    options.KeyManagement.KeyPath = "/mnt/shared/identity-keys";

    options.Events.RaiseErrorEvents = true;
    options.Events.RaiseInformationEvents = true;
    options.Events.RaiseFailureEvents = true;
    options.Events.RaiseSuccessEvents = true;
})
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();

app.UseIdentityServer();
app.UseAuthorization();

app.MapGet("/", () => "IdentityServer is running");

app.Run();
```

## Key lifecycle with these settings

1. **Announced** (7 days): published in JWKS but not used for signing, so APIs/clients cache it.
2. **Active** (60 days): signs tokens.
3. **Retired** (21 days): no longer signs, still in JWKS to validate outstanding tokens.
4. **Deleted**.

Make `PropagationTime` ≥ your APIs' JWKS cache duration (default 24h) and `RetentionDuration` ≥ your longest token lifetime.

## Load balancer considerations

- **Data Protection:** shared key ring + identical `SetApplicationName` on every node — the most common cause of "unable to unprotect key" errors.
- **Concurrent key creation:** a shared file path does **not** coordinate key creation between nodes; several nodes starting at once can create duplicate keys. In 8.1, registering Duende Storage (default instance) or Spaces enables a distributed key-creation lock (`KeyManagement.KeyCreationLockTimeout`, default 60s). Alternatively use the EF Core operational store for keys (database-backed). Pre-warming one node before scaling out also helps.
- File permissions on `/mnt/shared/identity-keys` must allow read/write for the app user on every node.
- **Issuer:** forward headers (`UseForwardedHeaders`) or set `IssuerUri` so all nodes emit the same `iss`.
- Automatic key management requires a Business/Standard (or higher) license.
