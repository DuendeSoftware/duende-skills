# Adding SAML 2.0 IdP support to Duende IdentityServer

SAML 2.0 IdP support is built into Duende IdentityServer 8 (Enterprise edition), so you don't need a separate package. You turn it on with `AddSaml()` and register service providers (SPs) next to your OIDC clients.

## Program.cs

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Saml.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
})
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddTestUsers(TestUsers.Users)
    // SAML needs an X.509 certificate for signing (not the developer RSA key)
    .AddSigningCredential(LoadCertificate(builder))
    .AddSaml()
    .AddInMemorySamlServiceProviders(Config.SamlServiceProviders);

builder.Services.AddRazorPages();

var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();   // also maps the SAML endpoints (metadata, SSO, SLO)
app.UseAuthorization();
app.MapRazorPages();

app.Run();

static System.Security.Cryptography.X509Certificates.X509Certificate2 LoadCertificate(WebApplicationBuilder b)
    => System.Security.Cryptography.X509Certificates.X509CertificateLoader.LoadPkcs12FromFile(
        b.Configuration["Saml:SigningCertPath"]!, b.Configuration["Saml:SigningCertPassword"]);

public static class Config
{
    // ... existing IdentityResources, ApiScopes, Clients ...

    public static IEnumerable<SamlServiceProvider> SamlServiceProviders =>
    [
        new SamlServiceProvider
        {
            EntityId = "https://crm.contoso.com",
            DisplayName = "Contoso CRM",
            AssertionConsumerServiceUrls =
            {
                new SamlEndpoint
                {
                    Location = "https://crm.contoso.com/saml/acs",
                    Binding = SamlBindings.HttpPost
                }
            },
            // Optional: the SP's certificate, used to validate signed AuthnRequests
            // SigningCertificates = { spCert },
            RequireSignedAuthnRequests = false,
            SignAssertions = true,
            NameIdFormat = SamlNameIdFormats.Persistent,
            AllowedClaims = { "sub", "email", "name" }
        }
    ];
}
```

## Notes

- **Metadata:** the IdP metadata is served at `https://<your-idp>/saml/metadata`. Give this URL to the CRM admin.
- **Signing:** SAML signs with XML-DSig, which needs an X.509 certificate. `AddDeveloperSigningCredential()` is not enough here.
- **License:** SAML IdP requires the Enterprise edition.
- **Login UI:** SAML SSO goes through the same login page as OIDC, so your existing account pages keep working.
- In production, load SPs from a database or a custom store instead of the in-memory list.

The exact type and property names (`SamlServiceProvider`, `SamlEndpoint`, `SamlBindings`) may differ slightly in your version. Check IntelliSense or the Duende docs.
