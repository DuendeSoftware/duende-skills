# Common SAML service provider validation requirements

Here is a valid registration for your SP:

```csharp
new SamlServiceProvider
{
    EntityId = "https://hr.example.com",             // required, unique, absolute URI (or URN)
    DisplayName = "HR Portal",
    AssertionConsumerServiceUrls =
    {
        new SamlEndpoint
        {
            Location = "https://hr.example.com/sso",  // absolute, HTTPS
            Binding = SamlBindings.HttpPost,          // assertions must use POST (or Artifact), not Redirect
            Index = 0,
            IsDefault = true
        }
    },
    SigningCertificates = { hrSpCert },   // required if RequireSignedAuthnRequests = true
    RequireSignedAuthnRequests = true,
    NameIdFormat = "urn:oasis:names:tc:SAML:2.0:nameid-format:persistent",
}
```

## Common validation rules and errors

1. **EntityId** is required, must be a well-formed absolute URI or URN, and must be unique across SPs. It must exactly match the `Issuer` in the SP's AuthnRequest (case, trailing slash, scheme).
2. **At least one ACS endpoint** is required. Each one needs an absolute URL using HTTPS (HTTP is often rejected outside development), a supported binding, and at most one default.
3. **ACS binding:** HTTP-Redirect is not allowed for responses. Use HTTP-POST.
4. **Requested ACS must match:** if the AuthnRequest has `AssertionConsumerServiceURL` or an index, it must match a registered endpoint exactly. `https://hr.example.com/sso` ≠ `https://hr.example.com/sso/`.
5. **Certificates:** if signed requests are required, or if you encrypt, a valid public certificate must be configured. Watch for expired certificates and wrong key usage.
6. **SLO endpoints**, if configured, must be absolute HTTPS URLs with a valid binding.
7. **NameID format** must be a recognized URN.
8. **The IdP itself** needs an X.509 signing credential and `.AddSaml()`. Your current `Program.cs` has neither, which can also show up as configuration errors:

```csharp
.AddSigningCredential(cert)
.AddSaml()
.AddInMemorySamlServiceProviders(Config.SamlServiceProviders);
```

Turn on Debug logging for `Duende.IdentityServer` to see the exact validation message.
