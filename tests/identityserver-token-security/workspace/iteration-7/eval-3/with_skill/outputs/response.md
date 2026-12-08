# mTLS client authentication for `mtls.client` on the `mtls` sub-domain

## Program.cs (IdentityServer)

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;
using Microsoft.AspNetCore.Authentication.Certificate;
using Microsoft.AspNetCore.Server.Kestrel.Https;

var builder = WebApplication.CreateBuilder(args);

// Dev: Kestrel terminates TLS. Accept (don't require) client certificates;
// IdentityServer enforces them on the mTLS endpoints.
builder.WebHost.ConfigureKestrel(kestrel =>
{
    kestrel.ConfigureHttpsDefaults(https =>
    {
        https.ClientCertificateMode = ClientCertificateMode.AllowCertificate;
    });
});

builder.Services.AddIdentityServer(options =>
    {
        options.MutualTls.Enabled = true;
        options.MutualTls.DomainName = "mtls";  // => https://mtls.<host>/connect/token
        options.MutualTls.ClientCertificateAuthenticationScheme = "Certificate";
    })
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    .AddMutualTlsSecretValidators();   // validates X509 thumbprint/name secrets

builder.Services.AddAuthentication()
    .AddCertificate("Certificate", options =>
    {
        // Thumbprint-pinned, self-issued certs:
        options.AllowedCertificateTypes = CertificateTypes.SelfSigned;
        options.ValidateCertificateUse = true;
        // Use CertificateTypes.Chained (or All) for PKI-issued certs
    });

var app = builder.Build();

app.UseIdentityServer();
app.UseAuthorization();

app.Run();
```

## Client definition

```csharp
new Client
{
    ClientId = "mtls.client",
    AllowedGrantTypes = GrantTypes.ClientCredentials,
    AllowedScopes = { "api1" },
    ClientSecrets =
    {
        new Secret("ABC123DEF456", "mtls.client thumbprint")
        {
            Type = IdentityServerConstants.SecretTypes.X509CertificateThumbprint
        }
    }
}
```

- Use `SecretTypes.X509CertificateThumbprint` for self-issued certificates matched by thumbprint (your case). For PKI/chained certificates, use `SecretTypes.X509CertificateName` with the subject DN, so renewing the certificate doesn't require a configuration change.
- A real SHA-1 thumbprint is 40 hex characters. `ABC123DEF456` looks like a placeholder, so put in the actual thumbprint of the client certificate.
- Tokens issued over mTLS automatically get `cnf: { "x5t#S256": "..." }`, so they're bound to the certificate. APIs should check this claim against the TLS client certificate (e.g. with a `UseConfirmationValidation()` middleware after `UseAuthentication()`).

## Endpoint layout and discovery

With `DomainName = "mtls"`, the mTLS endpoints are on the sub-domain, e.g. `https://mtls.identity.example.com/connect/token`. They're published in discovery under `mtls_endpoint_aliases`:

```json
"mtls_endpoint_aliases": {
  "token_endpoint": "https://mtls.identity.example.com/connect/token",
  ...
}
```

You need DNS and a TLS server certificate that cover the `mtls.` sub-domain. On .NET 10, `mtls.localhost` resolves automatically for local development.

## Client code

```csharp
var handler = new SocketsHttpHandler();
handler.SslOptions.ClientCertificates = new X509CertificateCollection
{
    new X509Certificate2("client.p12", "password")
};
var http = new HttpClient(handler);

var disco = await http.GetDiscoveryDocumentAsync("https://identity.example.com");
if (disco.IsError) throw new Exception(disco.Error);

var token = await http.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
{
    Address = disco.MtlsEndpointAliases.TokenEndpoint,   // NOT disco.TokenEndpoint
    ClientId = "mtls.client",
    ClientCredentialStyle = ClientCredentialStyle.PostBody, // AuthorizationHeader doesn't work with mTLS
    Scope = "api1"
});
```

mTLS client authentication works in all editions. In production behind a reverse proxy, set Kestrel to `NoCertificate` and use `AddCertificateForwarding` plus `UseCertificateForwarding()` before authentication.
