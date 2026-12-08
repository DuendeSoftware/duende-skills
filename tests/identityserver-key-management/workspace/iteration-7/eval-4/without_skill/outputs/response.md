# Multiple signing algorithms

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.KeyManagement.SigningAlgorithms = new[]
    {
        new SigningAlgorithmOptions(SecurityAlgorithms.RsaSha256) { UseX509Certificate = true }, // first = default
        new SigningAlgorithmOptions(SecurityAlgorithms.EcdsaSha256)
    };
})
    .AddInMemoryClients(new List<Client>
    {
        // web-app, machine-client unchanged ...
        new Client
        {
            ClientId = "mobile-app",
            RequireClientSecret = false,
            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            RedirectUris = { "com.example.mobile:/callback" },
            AllowedScopes = { "openid", "profile", "api1" },
            AllowedIdentityTokenSigningAlgorithms = { SecurityAlgorithms.EcdsaSha256 }
        }
    })
    .AddInMemoryApiScopes(/* ... */)
    .AddInMemoryIdentityResources(/* ... */);
```

- The first entry in `SigningAlgorithms` is the default for all tokens. RS256 keys get wrapped in an X.509 certificate (the `x5c` entry in JWKS).
- IdentityServer creates and rotates ES256 keys separately and publishes both in discovery.
- `AllowedIdentityTokenSigningAlgorithms` on the client makes its identity tokens use ES256. For access tokens, set `ApiResource.AllowedAccessTokenSigningAlgorithms`.
- `SecurityAlgorithms` comes from `Microsoft.IdentityModel.Tokens`.
