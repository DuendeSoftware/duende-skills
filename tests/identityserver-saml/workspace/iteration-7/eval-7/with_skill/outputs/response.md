# SAML support: packages, license, .NET version

**Separate NuGet package?** No. SAML 2.0 IdP support is **built into `Duende.IdentityServer` (v8.0+)**. Upgrade to 8.x and call `AddSaml()`:

```csharp
builder.Services.AddIdentityServer()
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddSaml()
    .AddInMemorySamlServiceProviders(Config.SamlServiceProviders);
```

The only extra package you might add is `Duende.IdentityServer.EntityFramework`, for the production EF Core SP and operational stores. That package isn't SAML-specific. (The old Rock Solid Knowledge SAML component isn't needed. If you're migrating from it, see the RSK migration notes: for example, `EncryptAssertions` isn't supported.)

**License edition:** SAML needs a **Standard Edition with the SAML add-on, Advanced Edition, or Custom Edition** license. Legacy Enterprise customers need a compatible license key in the new key-file format to enable SAML.

**.NET version:** IdentityServer 8.x targets current .NET, i.e. **.NET 10** (`net10.0`). Check the IdentityServer 8 release notes for the exact supported frameworks.

Also:
- Signing needs an X.509 certificate with a private key (Automatic Key Management handles this; `AddDeveloperSigningCredential()` doesn't).
- Add `DenyAuthenticationAsync` handling to your login page for SAML cancellation.
- If you upgrade from v7, run the EF migrations (`Update_DuendeIdentityServer_v8_0`) for the new SAML tables.
