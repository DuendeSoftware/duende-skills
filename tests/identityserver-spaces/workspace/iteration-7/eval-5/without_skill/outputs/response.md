# What Spaces does NOT isolate, and the risk of your plan

Spaces partitions IdentityServer **configuration and operational data**: clients, resources, scopes, persisted grants and server-side sessions, plus the issuer and URLs per space. Anything that lives outside those stores is only as isolated as you make it:

| Shared thing | Risk | Recommendation |
|---|---|---|
| **Signing keys** | Every space signs with the same key and the same JWKS. A token's signature is valid for any space. Isolation then depends only on issuer/audience checks in the APIs. Compromising one key compromises all tenants. | Use per-space keys (automatic key management per space). At minimum, enforce strict issuer and audience validation everywhere. |
| **Data Protection keys** | Cookies, state, and protected payloads from one space could be unprotected in another, unless purposes or app names are partitioned per space. | Partition by space (separate key ring or purpose per space). Don't disable partitioning. |
| **Redis cache** | Cache keys like `client:web` collide across tenants, which can leak or serve another tenant's config or tokens. | Prefix keys with the space ID, or use separate DBs or instances. |
| **User database** | Users aren't partitioned. A user in tenant A could sign in at tenant B. | Add a TenantId/SpaceId to users and filter on it at login and in profile service. Or use a separate DB per tenant. |

Also not isolated: the process, CPU and memory (noisy neighbors), logs and telemetry (tag them with the space), external IdPs, email/SMS providers, the license, and the hosting infrastructure.

**Bottom line:** sharing all four turns Spaces into mostly logical separation. Partition at least Data Protection and cache keys. Scope users per tenant. Prefer per-space signing keys.
