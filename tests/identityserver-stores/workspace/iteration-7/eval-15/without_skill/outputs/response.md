# Spaces with existing EF Core stores and a custom ISigningKeyStore

I can't speak in detail about "Spaces" from my own knowledge. If it's IdentityServer's multi-tenant/isolation feature, these are the things to check:

1. **Store scoping.** Every store has to be scoped per space. The EF Core configuration and operational stores need to filter or partition by space: separate schema, separate database, or a discriminator column. If Spaces only works with stores that know about it, plain EF stores that don't know about spaces could leak clients, grants or sessions across spaces. Check whether the EF package version you use supports Spaces, and whether new migrations are needed (for example, a space identifier column).
2. **Custom ISigningKeyStore.** This is the most likely trouble spot. Automatic key management saves keys through `ISigningKeyStore`. If your implementation doesn't know which space it's in, all spaces share one key set, or they overwrite or rotate each other's keys. You'll need to:
   - Resolve the current space (for example, from an injected context) inside `LoadKeysAsync`/`StoreKeyAsync`/`DeleteKeyAsync`, and partition storage by it.
   - Make sure the data protection used to protect the keys is configured in the same way.
   - Update the signature to match the current interface (for example, `CancellationToken` parameters in v8).
3. **Caching.** Cache keys for client/resource store caching and signing-key caching must include the space. Otherwise one space can be served another's cached data.
4. **Token cleanup / background services** run outside a request, so they have no "current space". Make sure they iterate over all spaces or are space-aware.
5. **Migrations.** If EF entities gain a space column, add migrations for both `ConfigurationDbContext` and `PersistedGrantDbContext`.

Recommendation: read the Spaces docs for the list of supported or required store implementations, test with two spaces, and assert that clients, grants and signing keys are isolated.
