# Duende IdentityServer license key

## Where to store it
Treat it like configuration (not strictly a secret, but don't hard-code it):
- `appsettings.json` / environment-specific settings, or
- environment variable, Azure Key Vault, AWS Secrets Manager, user-secrets for dev.

Alternatively drop a file named **`Duende_License.key`** in the content root; IdentityServer picks it up automatically.

## Configure it
```csharp
services.AddIdentityServer(options =>
{
    options.LicenseKey = Configuration["IdentityServer:LicenseKey"];
})
.AddConfigurationStore(...)
.AddOperationalStore(...);
```
appsettings.json:
```json
{ "IdentityServer": { "LicenseKey": "eyJhbGciOi..." } }
```
Environment variable: `IdentityServer__LicenseKey=...`.

In Startup you need `IConfiguration` injected (constructor `Startup(IConfiguration configuration)`); with minimal hosting use `builder.Configuration`.

## Without a license key
- IdentityServer still runs (development/testing, evaluation). It doesn't stop working.
- It logs warnings at startup (and, in recent versions, periodically / at shutdown summarizing usage) that no license is configured.
- Using it in production without a valid license violates the license terms (unless you qualify for the free Community Edition, which also requires a key).
- In recent versions (v7.x), exceeding limits or running unlicensed may produce more prominent errors in logs; features beyond your edition (e.g. key management, BFF, dynamic providers, server-side sessions, CIBA, DPoP depending on edition) are logged as violations.
- An expired key: IdentityServer keeps working but logs errors; renew before expiry.

Also confirm the edition covers features you use (e.g. automatic key management requires Business or higher) and the client count/issuer count.
