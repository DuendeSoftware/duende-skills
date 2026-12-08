# Security of dynamic IdP `ClientSecret` in Duende Storage

Yes, this one needs care. Client and API secrets created through `IClientAdmin` / `IApiResourceAdmin` are **hashed** when written: plaintext goes in and is never returned. **Dynamic identity provider settings such as the OIDC `ClientSecret` are different. They are stored *recoverably* (not hashed)**, because IdentityServer has to send the real secret to the upstream IdP when it authenticates. Anyone who can read the configuration database, or a backup of it, can read those upstream secrets.

## Registering the provider

```csharp
using Duende.IdentityServer.Admin;
using Duende.IdentityServer.Admin.IdentityProviders;
using Duende.IdentityServer.Stores.Storage.IdentityProviders;

builder.Services.AddIdentityServer()
    .AddStorage(s => s.AddMsSql(...))
    .AddConfigurationStorage()
    .AddOperationalStorage()
    .AddOidcDynamicProvider();   // registers the idp:oidc schema + handler

var provider = new CreateIdentityProvider { Scheme = "entra-contoso", Type = "oidc", DisplayName = "Contoso" };
provider.ExtendedProperties.Set(DefaultOidcProviderSchema.Authority, "https://login.microsoftonline.com/<tenant>/v2.0");
provider.ExtendedProperties.Set(DefaultOidcProviderSchema.ClientId, "…");
provider.ExtendedProperties.Set(DefaultOidcProviderSchema.ClientSecret, await vault.GetSecretAsync("contoso-idp", ct)); // never hard-code
var result = await idpAdmin.CreateAsync(provider, ct);
if (!result.IsSuccess) throw new InvalidOperationException(string.Join("; ", result.Errors));
```

Settings live in `ExtendedProperties` and are validated against the `idp:oidc` schema.

## Controls to put in place
1. **Encryption in transit:** TLS to the database (`Encrypt=True`, a valid certificate, no `TrustServerCertificate` in production).
2. **Encryption at rest:** TDE, an encrypted disk or a managed DB with encryption. Consider Always Encrypted or column-level encryption if your threat model needs it.
3. **Least-privilege DB access:** only the IdentityServer app identity (and the migration identity) gets access. **Don't give people or tools direct read access to the configuration store as a shortcut for an authorized admin API.** Reporting, support and BI tools must not read those tables.
4. **Protected backups:** backups and copies (dev/test refreshes) contain the recoverable secrets. Encrypt them, restrict who can restore them, and scrub or replace IdP secrets in non-production copies.
5. **Admin API protection:** `IIdentityProviderAdmin` is a .NET service. Expose it only behind authentication and a strong authorization policy, anti-forgery for browser UIs, and audit logging. Never return the secret to the UI or write it to logs.
6. **Source of truth and rotation:** keep the upstream secret in a vault and push it through the admin API. Rotate it regularly, and right away if the DB or a backup is exposed. Where the upstream IdP supports it, prefer `private_key_jwt` or certificate credentials over shared secrets.
7. **Migrations:** when you move IdPs from EF Core, move the secret values only through a protected process.
