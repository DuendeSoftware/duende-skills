# Confidential web client using `private_key_jwt` (X.509)

The client signs a JWT client assertion with its private key; IdentityServer validates it with the **public** certificate registered as a client secret. No shared secret is transmitted.

## Program.cs

```csharp
using System.Security.Cryptography.X509Certificates;
using Duende.IdentityServer;
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

// Public certificate only (Base64 DER, no private key) - from config/vault
var clientCertBase64 = builder.Configuration["Clients:WebApp:CertificateBase64"]
    ?? throw new InvalidOperationException("Missing client certificate");

builder.Services.AddIdentityServer(options =>
{
    options.Events.RaiseErrorEvents = true;
    options.Events.RaiseInformationEvents = true;
    options.Events.RaiseFailureEvents = true;
    options.Events.RaiseSuccessEvents = true;

    // 8.1: limit assertion lifetime and enforce strict aud (RFC 7523bis)
    options.MaxPrivateKeyJwtLifetime = 300;
    options.StrictClientAssertionAudienceValidation = true;
})
    .AddInMemoryIdentityResources(new IdentityResource[]
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    })
    .AddInMemoryApiScopes(new[] { new ApiScope("api1") })
    .AddInMemoryClients(new[]
    {
        new Client
        {
            ClientId = "webapp",
            ClientName = "Web App",

            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,

            // Asymmetric credential instead of a shared secret
            ClientSecrets =
            {
                new Secret
                {
                    Type = IdentityServerConstants.SecretTypes.X509CertificateBase64,
                    Value = clientCertBase64
                }
                // Alternatively: Type = SecretTypes.JsonWebKey with a JWK
            },

            RedirectUris = { "https://webapp.example.com/signin-oidc" },
            PostLogoutRedirectUris = { "https://webapp.example.com/signout-callback-oidc" },
            FrontChannelLogoutUri = "https://webapp.example.com/signout-oidc",

            AllowOfflineAccess = true,
            AllowedScopes =
            {
                IdentityServerConstants.StandardScopes.OpenId,
                IdentityServerConstants.StandardScopes.Profile,
                "api1"
            }
        }
    })
    // Registers the private_key_jwt secret parser + validator
    .AddJwtBearerClientAuthentication();

var app = builder.Build();
app.UseIdentityServer();
app.UseAuthorization();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

## Client app (ASP.NET Core OIDC handler)

The web app holds the **private key** and creates the assertion at the token endpoint, e.g. using `Duende.AccessTokenManagement.OpenIdConnect`'s `IClientAssertionService`, or manually in `OnAuthorizationCodeReceived`:

```csharp
options.Events.OnAuthorizationCodeReceived = ctx =>
{
    ctx.TokenEndpointRequest!.ClientAssertionType =
        "urn:ietf:params:oauth:client-assertion-type:jwt-bearer";
    ctx.TokenEndpointRequest.ClientAssertion = CreateClientAssertion(); // signed with cert private key
    return Task.CompletedTask;
};
```

Assertion claims: `iss` = `sub` = `webapp`, `aud` = IdentityServer issuer, `jti` unique, short `exp`, `iat`; header `typ: client-authentication+jwt` when strict validation is on.

## Notes

- Register only the public certificate; keep the private key in a vault/HSM on the client.
- Multiple secrets allow certificate rollover (add the new cert before the old expires).
- For even stronger binding consider mTLS (`options.MutualTls.Enabled = true` + `AddMutualTlsSecretValidators()`).
