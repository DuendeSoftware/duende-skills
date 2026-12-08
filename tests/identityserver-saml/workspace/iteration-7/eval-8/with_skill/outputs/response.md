# SAML SP validation requirements

Every SP store is wrapped by `ValidatingSamlServiceProviderStore<T>`. **An invalid SP is treated as if it doesn't exist**, so you'll see "unknown service provider" style errors rather than a clear exception. The in-memory store also validates when SPs are added.

## Checklist
1. **`EntityId` is required.** It must match the `Issuer` in the SP's AuthnRequest exactly (`https://hr.example.com`; watch the trailing slash).
2. **At least one ACS URL, with `SamlBinding.HttpPost`.** HTTP-Redirect (or Artifact) ACS bindings fail validation. Use `Index`/`IsDefault`.
3. **`AllowedScopes` is required (at least one).** Only identity resources (`openid`, `profile`, `email`, ...), not API scopes like `api1`.
4. **Positive lifetimes.** `AssertionLifetime` etc., if you set them, must be > 0.
5. **Unique `EntityId`.** A duplicate in `AddInMemorySamlServiceProviders` throws `ArgumentException`.
6. **`Enabled = true`.** Disabled SPs aren't returned.
7. **SLO URLs** must use `HttpRedirect`. An HttpPost one loads, but SLO is silently skipped.
8. **Signed requests.** `RequireSignedAuthnRequests` / `WantAuthnRequestsSigned` default to true. Either register the SP's signing certificate in `Certificates`, or turn it off for SPs that don't sign. Otherwise the requests are rejected at runtime.
9. Signature algorithms in `AllowedSignatureAlgorithms` must match what the SP uses (for example rsa-sha256).

## Working configuration

```csharp
builder.Services.AddIdentityServer(options => options.EmitStaticAudienceClaim = true)
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddTestUsers(TestUsers.Users)
    .AddSaml()
    .AddInMemorySamlServiceProviders(Config.SamlServiceProviders);

public static IEnumerable<SamlServiceProvider> SamlServiceProviders =>
[
    new SamlServiceProvider
    {
        EntityId = "https://hr.example.com",
        DisplayName = "HR",
        Enabled = true,
        AssertionConsumerServiceUrls =
        [
            new IndexedEndpoint
            {
                Location = "https://hr.example.com/sso",
                Binding = SamlBinding.HttpPost,     // must be POST
                Index = 0,
                IsDefault = true
            }
        ],
        AllowedScopes = ["openid", "profile", "email"],  // identity resources only
        DefaultNameIdFormat = SamlNameIdFormat.EmailAddress,
        SigningBehavior = SamlSigningBehavior.SignResponse,
        RequireSignedAuthnRequests = true,
        Certificates =
        [
            new ServiceProviderCertificate { Certificate = hrSigningCert, Use = KeyUse.Signing }
        ],
        AssertionLifetime = TimeSpan.FromMinutes(5)
    }
];
```

## Debugging
- Turn on Debug logging for `Duende.IdentityServer` to see the validation messages.
- Use `saml.AuthnRequestErrorInspector` (and the logout inspectors) in `AddSaml(...)` to look at rejected requests.
- Add custom rules with `ISamlServiceProviderConfigurationValidator`.
- Also check that your signing credential is an X.509 certificate with a private key. The developer signing credential doesn't work for SAML.
