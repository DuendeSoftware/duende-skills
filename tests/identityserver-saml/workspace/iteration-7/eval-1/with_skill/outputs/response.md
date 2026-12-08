# Adding SAML 2.0 IdP support to your IdentityServer

SAML 2.0 IdP support is **built into Duende.IdentityServer 8.0+**, so you don't need another NuGet package. Your `Duende.IdentityServer` 8.0.0 reference is enough. You do need a **Standard (with the SAML add-on), Advanced, or Custom Edition** license.

## Program.cs

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Saml;          // SAML model types (namespace may vary by version)

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
})
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddTestUsers(TestUsers.Users)
    .AddSaml(saml =>
    {
        // Optional. The default is {host}/Saml2
        // saml.EntityId = "https://idp.contoso.com/Saml2";
        saml.DefaultClaimMappings = new Dictionary<string, string>
        {
            ["name"]  = "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/name",
            ["email"] = "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress"
        };
    })
    .AddInMemorySamlServiceProviders(Config.SamlServiceProviders); // dev only; use EF Core store in prod

builder.Services.AddRazorPages();

var app = builder.Build();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();   // also maps the /Saml2 endpoints
app.UseAuthorization();
app.MapRazorPages();

app.Run();

public static class Config
{
    // ... IdentityResources, ApiScopes, Clients unchanged ...

    public static IEnumerable<SamlServiceProvider> SamlServiceProviders =>
    [
        new SamlServiceProvider
        {
            EntityId = "https://crm.contoso.com",
            DisplayName = "Contoso CRM",

            // ACS: HTTP-POST is the only supported binding
            AssertionConsumerServiceUrls =
            [
                new IndexedEndpoint
                {
                    Location = "https://crm.contoso.com/saml/acs",
                    Binding = SamlBinding.HttpPost,
                    Index = 0,
                    IsDefault = true
                }
            ],

            // Required: identity resources whose claims the SP may receive
            AllowedScopes = ["openid", "profile", "email"],

            DefaultNameIdFormat = SamlNameIdFormat.EmailAddress,  // NameID = email claim
            SigningBehavior = SamlSigningBehavior.SignResponse,   // recommended (default is SignAssertion)

            // Set this to true and add the SP's signing cert once you have it:
            RequireSignedAuthnRequests = false,
            // Certificates = [ new ServiceProviderCertificate { Certificate = crmCert, Use = KeyUse.Signing } ],

            AllowIdpInitiated = false // SP-initiated only (default; IdP-initiated has CSRF risk)
        }
    ];
}
```

> `RequireSignedAuthnRequests` / `SamlOptions.WantAuthnRequestsSigned` default to `true`. If the CRM signs its AuthnRequests, register its public certificate in `Certificates` and leave signing required. Only turn it off if the SP can't sign.

## Signing key

SAML signing needs an **X.509 certificate with a private key**. Automatic Key Management (RSA) wraps its keys automatically. `AddDeveloperSigningCredential()` and raw RSA keys **don't work** for SAML. In that case use `.AddSigningCredential(x509CertWithPrivateKey)`.

## Login page: cancellation

Update your login page's "Cancel" handler to call `DenyAuthenticationAsync` when the request is a SAML request, so the SP gets a proper error response:

```csharp
var context = await _interaction.GetAuthenticationContextAsync(Input.ReturnUrl, HttpContext.RequestAborted);
if (context is SamlAuthenticationContext saml)
{
    await _interaction.DenyAuthenticationAsync(saml.StateId /* ... */);
    return Redirect(Input.ReturnUrl);
}
```

## Endpoints to give to the CRM team

| Purpose | URL |
|---|---|
| IdP metadata (entity ID, certs, SSO/SLO URLs) | `https://<your-idp>/Saml2` |
| SSO (AuthnRequest, Redirect/POST) | `https://<your-idp>/Saml2/SSO` |
| SLO | `https://<your-idp>/Saml2/SLO` |

The simplest way to configure the CRM is to point it at the metadata URL.

## Notes
- The claim pipeline is AllowedScopes → RequestedClaimTypes (optional) → ClaimMappings → `<saml:Attribute>`.
- For production, swap `AddInMemorySamlServiceProviders` for the EF Core configuration store (`Duende.IdentityServer.EntityFramework`) or a custom `ISamlServiceProviderStore`.
- To add Single Logout, add `SingleLogoutServiceUrls` with `SamlBinding.HttpRedirect`.
