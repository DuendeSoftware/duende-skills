# SAML support in Duende IdentityServer: package, license and .NET version

- **Separate NuGet package?** For the built-in SAML 2.0 IdP support in Duende IdentityServer 8, no. It ships in the main `Duende.IdentityServer` package, and you turn it on with `.AddSaml()`. Older versions (7.x and earlier) had no native SAML IdP. There you'd use the third-party Rock Solid Knowledge SAML2P component (`Rsk.Saml`, licensed separately) or a separate add-on.
- **License:** SAML requires the **Enterprise** edition. Starter and Business don't include it. Without a valid license it may still run in development or trial mode, with warnings.
- **.NET version:** IdentityServer 8 targets current .NET. Use **.NET 10** (LTS). The `net10.0` target in your project is correct.

Minimal setup:

```xml
<PackageReference Include="Duende.IdentityServer" Version="8.0.0" />
```

```csharp
builder.Services.AddIdentityServer()
    .AddSigningCredential(x509Cert)   // SAML needs an X.509 certificate
    .AddSaml()
    .AddInMemorySamlServiceProviders(serviceProviders);
```

Check the current Duende pricing and docs for exact edition details, because these can change.
