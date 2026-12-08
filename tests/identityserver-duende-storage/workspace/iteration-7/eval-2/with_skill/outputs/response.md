# Is Duende Storage replacing EF Core?

**No.** Duende Storage arrived in IdentityServer 8.1 as an **opt-in** persistence provider. The Entity Framework Core provider (`AddConfigurationStore` / `AddOperationalStore`, the classic tables) is still **fully supported** and is not deprecated. The store interfaces (`IClientStore`, `IResourceStore`, `IPersistedGrantStore`, …) are the same, so the IdentityServer runtime works the same way with either provider.

## You don't have to migrate. Do it only if you need something Duende Storage adds:

| Capability | EF Core stores | Duende Storage |
|---|---|---|
| Supported configuration **admin APIs** (`IClientAdmin`, `IApiScopeAdmin`, `IApiResourceAdmin`, `IIdentityResourceAdmin`, `IIdentityProviderAdmin`, `ISamlServiceProviderAdmin`) | ❌ (`NotSupportedException`) | ✅ |
| Schema-validated custom properties (data extension schemas) | ❌ | ✅ |
| Consistent querying (SCIM filters, paging, continuation tokens) and optimistic concurrency on SQL Server/PostgreSQL/Oracle | Your own code | ✅ |
| Storage pools for **Spaces** (multi-tenant) | ❌ (EF stores + Spaces fails at startup) | ✅ |
| Shared persistence with Duende **User Management** | ❌ | ✅ |
| Your own EF migrations, EF tooling, existing admin UI built on the DbContexts | ✅ | You'd rebuild it on the admin APIs |

## Recommendation
- Everything works and you don't need any of the above → **stay on EF Core**.
- You plan to use Spaces or User Management, or you want a supported admin API or typed custom properties → plan a migration.

## If you do migrate later
- There's **no automatic or in-place migration**, because the schemas are different. Deploy the Duende Storage schema (`duende storage migrate`). Export configuration from the EF contexts and import it **through the admin APIs**: scopes and identity resources first, then compare counts. Never write rows directly.
- **Secrets:** EF stores one-way hashes, but the admin APIs take plaintext. Re-provision secrets from a vault, or rotate them.
- **Operational data** (grants, refresh/reference tokens, sessions, keys) has no supported transfer path. Plan a controlled reset in a maintenance window, and keep signing keys continuous so JWT access tokens stay valid.
- Rehearse on a production-like copy. Keep the EF database read-only as a rollback option. Don't dual-write.

The 8.1 upgrade itself does **not** require any change to your EF-based setup.
