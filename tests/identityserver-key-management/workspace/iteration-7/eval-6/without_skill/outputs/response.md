# Manual rotation: Phase 2

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.KeyManagement.Enabled = false;
})
    .AddSigningCredential(LoadNewKey(), SecurityAlgorithms.RsaSha256)   // new key now signs
    .AddValidationKey(new SecurityKeyInfo
    {
        Key = LoadOldKey(),
        SigningAlgorithm = SecurityAlgorithms.RsaSha256
    })                                                                  // old key still in JWKS for validation
    .AddInMemoryClients(/* ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryIdentityResources(/* ... */);
```

If `LoadOldKey()` returns an `X509Certificate2`, you can call `.AddValidationKey(LoadOldKey())` directly.

**Phase 3:** once the longest-lived token signed with the old key has expired, remove `AddValidationKey`.
