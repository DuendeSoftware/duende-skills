# Migrating from a static key to automatic key management: Phase 1

In Phase 1, the static key keeps signing tokens. Automatic key management is turned on so it starts creating managed keys and publishing them in discovery. Your existing key stays the active signing credential.

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.KeyManagement.Enabled = true; // start creating and announcing managed keys
})
    .AddSigningCredential(GetSigningKeyFromVault(), SecurityAlgorithms.RsaSha256) // static key still signs
    .AddInMemoryClients(/* ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryIdentityResources(/* ... */);
```

When you register a signing credential explicitly, it takes priority for signing. The managed keys are created and published in JWKS but aren't used to sign yet.

The next phases:
- **Phase 2**, after at least the propagation time or longest JWKS cache: make the managed key the signer by moving the vault key to `AddValidationKey(GetSigningKeyFromVault())`.
- **Phase 3**, after the longest token lifetime: remove the static key completely.

Make sure the key store and Data Protection are persistent and shared before you enable this.
