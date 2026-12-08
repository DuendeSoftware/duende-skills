# Configuring the Duende IdentityServer license key

## Where to store it
Treat the license key as a secret configuration value. **Never put it in source-controlled `appsettings.json`.** Good options:
- **Local development:** user secrets (`dotnet user-secrets set "IdentityServer:LicenseKey" "<key>"`)
- **Servers or containers:** the environment variable `IdentityServer__LicenseKey`
- **Cloud:** Azure Key Vault, AWS Secrets Manager or HashiCorp Vault, connected through the configuration system

## How to configure it
Migrated to minimal hosting (`Program.cs`):
```csharp
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
    {
        options.LicenseKey = builder.Configuration["IdentityServer:LicenseKey"];
    })
    .AddEntityFrameworkConfigurationStore(options => { /* same as before */ })
    .AddEntityFrameworkOperationalStore(options => { /* same as before */ });
```
If you keep `Startup.cs`, inject `IConfiguration` and do the same thing inside `services.AddIdentityServer(options => ...)`. Duende also picks up a `Duende_License.key` file in the content root, but reading the key from configuration is clearer.

Example with Key Vault:
```csharp
builder.Configuration.AddAzureKeyVault(new Uri(vaultUri), new DefaultAzureCredential());
// secret name: IdentityServer--LicenseKey
```

## What happens without a key
- IdentityServer still runs, in **community/trial mode**, and **logs a warning at startup** (plus usage-related warnings). This is fine for development, testing and evaluation.
- **You need a valid license for production use** (unless you qualify for the free Community Edition, which also requires a key). Running in production without one breaks the license terms.
- If the key doesn't match the features you use (for example automatic key management, server-side sessions, dynamic providers, or more clients than your edition allows), IdentityServer logs warnings or errors that tell you which feature is outside your edition.

## Which edition?
Count your clients. Interactive clients use `authorization_code`; non-interactive clients use `client_credentials`. The Migration Analysis Tool reports both counts. Also check which features you need: automatic key management needs the Standard add-on or Advanced. If you don't have it, replace `AddDeveloperSigningCredential()` with `AddSigningCredential(...)`.
