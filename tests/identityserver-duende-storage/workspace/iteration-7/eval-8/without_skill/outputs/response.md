# Migration plan: EF Core stores → Duende Storage

1. **Assess.** Check version compatibility, feature parity (custom stores, extended properties) and the supported database. Read the Duende migration docs.
2. **Prepare the schema.** Create the new schema in a separate database or schema, using scripts applied by CI/CD.
3. **Migrate configuration data.** This covers clients, scopes, API resources, identity resources and identity providers. Write a tool that reads through the EF `ConfigurationDbContext`, maps entities to models (`ToModel()`) and writes them through the new admin API. Verify counts and diffs.
   - **Secrets:** client secrets are stored as SHA-256 or SHA-512 hashes. Copy the hashed values as they are; you can't and shouldn't re-hash them. Keep `Type`, `Expiration` and `Description`. Reversible secrets, such as upstream IdP secrets, need re-encryption if the new store protects them differently.
4. **Operational data** (grants, refresh tokens, consents, device codes, server-side sessions, signing keys):
   - **Signing keys:** migrate them, or keep the same Data Protection keys and key store. Otherwise existing tokens fail validation. At minimum, publish the old keys for validation until they expire.
   - **Refresh tokens and consents:** migrate the persisted grants, keeping keys, which are hashed handles, and expiry. Otherwise users must sign in again and clients must re-authorize.
   - **Short-lived data** (codes, PAR, device codes): don't migrate. Drain them during a brief maintenance window.
   - **Sessions:** migrate the server-side sessions, or accept that users are signed out.
   - Self-contained JWT access tokens keep working if the signing keys are preserved.
5. **Cut over.** Freeze admin changes, make a final delta sync, switch the configuration, and do a blue/green deployment.
6. **Validate.** Run smoke tests: token requests, refresh, logout, introspection.
7. **Roll back.** Keep the EF database read-only for N days so you can switch back.
8. **Decommission** the EF stores after the longest refresh-token lifetime has passed.
