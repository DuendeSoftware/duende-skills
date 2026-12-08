# mTLS behind Nginx (TLS termination) with the `mtls` subdomain

Since Nginx terminates TLS, the client-certificate handshake happens at Nginx. Nginx must request the cert, then forward it to IdentityServer in a header; ASP.NET Core rebuilds the certificate from that header.

## Nginx
```nginx
# Normal host
server {
    listen 443 ssl;
    server_name identity.example.com;
    ssl_certificate     /etc/ssl/identity.crt;
    ssl_certificate_key /etc/ssl/identity.key;
    location / {
        proxy_pass http://identityserver:8080;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-SSL-CERT "";   # strip spoofed header
    }
}

# mTLS host
server {
    listen 443 ssl;
    server_name mtls.identity.example.com;
    ssl_certificate     /etc/ssl/mtls.identity.crt;
    ssl_certificate_key /etc/ssl/mtls.identity.key;

    ssl_verify_client optional_no_ca;   # or "on" + ssl_client_certificate for CA-issued certs
    ssl_verify_depth 3;

    location / {
        proxy_pass http://identityserver:8080;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-SSL-CERT $ssl_client_escaped_cert;  # URL-encoded PEM
    }
}
```
Always overwrite the header so clients can't inject one, and only accept it from the proxy network.

## IdentityServer
```csharp
using Microsoft.AspNetCore.HttpOverrides;

builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
    o.KnownProxies.Add(IPAddress.Parse("10.0.0.10")); // your Nginx
});

builder.Services.AddCertificateForwarding(o =>
{
    o.CertificateHeader = "X-SSL-CERT";
    o.HeaderConverter = value =>
    {
        if (string.IsNullOrWhiteSpace(value)) return null!;
        var pem = Uri.UnescapeDataString(value);
        return X509Certificate2.CreateFromPem(pem);
    };
});

builder.Services.AddIdentityServer(options =>
{
    options.MutualTls.Enabled = true;
    options.MutualTls.ClientCertificateAuthenticationScheme = "Certificate";
    options.MutualTls.DomainName = "mtls";   // => mtls.identity.example.com
})
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    .AddMutualTlsSecretValidators();

builder.Services.AddAuthentication()
    .AddCertificate("Certificate", o =>
    {
        o.AllowedCertificateTypes = CertificateTypes.All;
        o.RevocationMode = X509RevocationMode.NoCheck;
    });

var app = builder.Build();
app.UseForwardedHeaders();
app.UseCertificateForwarding();   // before UseIdentityServer
app.UseIdentityServer();
app.UseAuthorization();
app.Run();
```

## Client definitions
Use `SecretTypes.X509CertificateThumbprint` or `X509CertificateName` secrets for client authentication (or keep secrets and use `AlwaysEmitConfirmationClaim` for binding only).

## Discovery
`/.well-known/openid-configuration` (on the main host) includes:
```json
"tls_client_certificate_bound_access_tokens": true,
"mtls_endpoint_aliases": {
  "token_endpoint": "https://mtls.identity.example.com/connect/token",
  "revocation_endpoint": "https://mtls.identity.example.com/connect/revocation",
  "introspection_endpoint": "https://mtls.identity.example.com/connect/introspect",
  "device_authorization_endpoint": "https://mtls.identity.example.com/connect/deviceauthorization"
}
```
Clients (e.g. `Duende.IdentityModel`'s `GetDiscoveryDocumentAsync`) read `MtlsEndpointAliases.TokenEndpoint` and send their cert there. DNS and a TLS cert must exist for `mtls.identity.example.com`, and the forwarded Host header must be preserved so IdentityServer recognizes the subdomain.
