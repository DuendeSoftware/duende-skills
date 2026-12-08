# mTLS client authentication for `mtls.client`

## 1. Enable mTLS in IdentityServer and the cert validator
```csharp
builder.Services.AddIdentityServer(options =>
{
    options.MutualTls.Enabled = true;
    options.MutualTls.ClientCertificateAuthenticationScheme = "Certificate";
    // Endpoints served on https://mtls.<your-domain>/connect/...
    options.MutualTls.DomainName = "mtls";
})
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    .AddMutualTlsSecretValidators();   // thumbprint + name validators

builder.Services.AddAuthentication()
    .AddCertificate("Certificate", options =>
    {
        options.AllowedCertificateTypes = CertificateTypes.All; // self-signed allowed for thumbprint auth
        options.RevocationMode = X509RevocationMode.NoCheck;
    });
```
Package: `Microsoft.AspNetCore.Authentication.Certificate`.

## 2. Kestrel: ask for client certificates
```csharp
builder.WebHost.ConfigureKestrel(k =>
{
    k.ConfigureHttpsDefaults(h =>
        h.ClientCertificateMode = ClientCertificateMode.AllowCertificate);
});
```
`AllowCertificate` so normal (non‑mTLS) endpoints still work. With the subdomain strategy you can also host `mtls.example.com` on its own listener with `RequireCertificate`.

## 3. Client
```csharp
new Client
{
    ClientId = "mtls.client",
    AllowedGrantTypes = GrantTypes.ClientCredentials,
    ClientSecrets =
    {
        new Secret("ABC123DEF456", "mTLS thumbprint")
        {
            Type = IdentityServerConstants.SecretTypes.X509CertificateThumbprint
        }
    },
    AllowedScopes = { "api1" }
}
```
(Alternatively `SecretTypes.X509CertificateName` with the subject DN for CA-issued certs.)

## 4. Discovery and DNS
With `DomainName = "mtls"`, discovery publishes `mtls_endpoint_aliases`, e.g. `https://mtls.identity.example.com/connect/token`. You need DNS + a TLS certificate for the `mtls.` host. Clients call that alias and present their cert; IdentityServer authenticates them by thumbprint and adds a `cnf` `x5t#S256` claim to the access token (certificate-bound tokens).

Ensure middleware order: `app.UseIdentityServer()` before `UseAuthorization()` (it calls authentication internally).
