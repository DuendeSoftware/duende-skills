# Shared file-system key store, 1-hour cache, 4096-bit RSA

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.KeyManagement.KeyPath = "/mnt/shared/identity-keys";
    options.KeyManagement.KeyCacheDuration = TimeSpan.FromHours(1); // default is 24 hours
    options.KeyManagement.RsaKeySize = 4096;                        // default is 2048
})
    .AddInMemoryClients(/* ... */)
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryIdentityResources(/* ... */);
```

Also make Data Protection shared, because the key files are encrypted with it:

```csharp
builder.Services.AddDataProtection()
    .PersistKeysToFileSystem(new DirectoryInfo("/mnt/shared/dataprotection-keys"))
    .SetApplicationName("IdentityServer");
```

Make sure every instance can read and write the share, and lock its permissions down. A 4096-bit key makes signing slower, so expect higher CPU use per token. This only applies to keys created from now on; existing keys keep their size until they rotate out.
