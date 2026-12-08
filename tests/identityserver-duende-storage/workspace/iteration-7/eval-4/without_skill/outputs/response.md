# Security of dynamic provider client secrets

Yes, there are concerns. An upstream OIDC provider's client secret is a **reversible secret**: IdentityServer has to send it to the upstream token endpoint, so it can't be hashed like the client secrets IdentityServer stores for its own clients. It is often saved as plain text in the `Properties` and identity provider tables unless you protect it.

Recommendations:
- **Encrypt at rest.** Use ASP.NET Core Data Protection (`IDataProtector.Protect`) before you store the secret and `Unprotect` when you build the options. Configure Data Protection with persisted, protected keys shared across nodes. You can also use database-level encryption (TDE or Always Encrypted).
- Better still, keep secrets in **Key Vault or another secrets manager** and store only a reference. Resolve it in a custom `IIdentityProviderStore` or in a configure-options hook.
- Prefer **`private_key_jwt`** or mTLS to the upstream provider, so there is no shared secret at all.
- Restrict who can call `IIdentityProviderAdmin`, audit-log changes, never return the secret in admin read APIs or logs, and rotate secrets regularly.
- Limit read access to the database and to its backups.
