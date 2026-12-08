# mTLS behind an Nginx reverse proxy (TLS terminated at Nginx), `mtls` sub-domain

Nginx terminates TLS, so Kestrel never sees the TLS handshake. Nginx has to **request and verify** the client certificate and **forward** it in a header. IdentityServer then rebuilds the certificate from that header with ASP.NET Core certificate forwarding.

## 1. Nginx

Use a separate server block for the `mtls.` sub-domain, so only that host asks for client certificates:

```nginx
# Regular host: no client certs
server {
    listen 443 ssl;
    server_name identity.example.com;
    ssl_certificate     /etc/ssl/identity.crt;
    ssl_certificate_key /etc/ssl/identity.key;

    location / {
        proxy_set_header X-SSL-CERT "";              # never trust client-supplied value
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_pass http://identityserver:5000;
    }
}

# mTLS host
server {
    listen 443 ssl;
    server_name mtls.identity.example.com;
    ssl_certificate     /etc/ssl/mtls.identity.crt;   # must cover mtls.* (or wildcard)
    ssl_certificate_key /etc/ssl/mtls.identity.key;

    ssl_client_certificate /etc/ssl/client-ca-bundle.pem; # CAs you trust for clients
    ssl_verify_client optional;          # or optional_no_ca for self-signed/thumbprint clients
    ssl_verify_depth 3;

    location / {
        # Always OVERWRITE the header so clients can't spoof a certificate
        proxy_set_header X-SSL-CERT $ssl_client_escaped_cert;   # URL-encoded PEM
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_pass http://identityserver:5000;
    }
}
```

The Nginx-to-Kestrel hop should run on a private network (or itself over TLS), and Kestrel must not be reachable directly. Otherwise anyone could send `X-SSL-CERT`.

## 2. IdentityServer Program.cs

```csharp
using System.Security.Cryptography.X509Certificates;
using Microsoft.AspNetCore.Authentication.Certificate;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.AspNetCore.Server.Kestrel.Https;

var builder = WebApplication.CreateBuilder(args);

// Proxy terminates TLS: Kestrel never negotiates a client certificate
builder.WebHost.ConfigureKestrel(k =>
    k.ConfigureHttpsDefaults(h => h.ClientCertificateMode = ClientCertificateMode.NoCertificate));

builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
    o.KnownProxies.Add(System.Net.IPAddress.Parse("10.0.0.10")); // your Nginx
});

builder.Services.AddCertificateForwarding(options =>
{
    options.CertificateHeader = "X-SSL-CERT";
    options.HeaderConverter = headerValue =>
    {
        if (string.IsNullOrWhiteSpace(headerValue)) return null!;
        var pem = Uri.UnescapeDataString(headerValue);   // $ssl_client_escaped_cert is URL-encoded PEM
        return X509Certificate2.CreateFromPem(pem);
    };
});

builder.Services.AddIdentityServer(options =>
    {
        options.MutualTls.Enabled = true;
        options.MutualTls.DomainName = "mtls";   // https://mtls.identity.example.com/connect/token
        options.MutualTls.ClientCertificateAuthenticationScheme = "Certificate";
    })
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    .AddMutualTlsSecretValidators();

builder.Services.AddAuthentication()
    .AddCertificate("Certificate", options =>
    {
        options.AllowedCertificateTypes = CertificateTypes.Chained; // production PKI
        // Use CertificateTypes.All if you also accept self-signed thumbprint-pinned clients
    });

var app = builder.Build();

app.UseForwardedHeaders();       // correct scheme/host so mtls.* URLs and the issuer are right
app.UseCertificateForwarding();  // MUST be before authentication / IdentityServer
app.UseIdentityServer();         // includes UseAuthentication
app.UseAuthorization();

app.Run();
```

Clients are configured with `SecretTypes.X509CertificateName` (subject DN, for PKI) or `SecretTypes.X509CertificateThumbprint` (self-signed) secrets. Tokens issued through the mTLS endpoint get `cnf.x5t#S256`.

## 3. How clients discover the mTLS token endpoint

IdentityServer publishes the mTLS endpoints in discovery under **`mtls_endpoint_aliases`** (RFC 8705):

```json
{
  "issuer": "https://identity.example.com",
  "token_endpoint": "https://identity.example.com/connect/token",
  "mtls_endpoint_aliases": {
    "token_endpoint": "https://mtls.identity.example.com/connect/token",
    "revocation_endpoint": "https://mtls.identity.example.com/connect/revocation",
    "introspection_endpoint": "https://mtls.identity.example.com/connect/introspect",
    "device_authorization_endpoint": "https://mtls.identity.example.com/connect/deviceauthorization"
  }
}
```

Client code:

```csharp
var handler = new SocketsHttpHandler();
handler.SslOptions.ClientCertificates = new X509CertificateCollection { clientCert };
var http = new HttpClient(handler);

var disco = await http.GetDiscoveryDocumentAsync("https://identity.example.com");
var token = await http.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
{
    Address = disco.MtlsEndpointAliases.TokenEndpoint,     // not disco.TokenEndpoint
    ClientId = "mtls.client",
    ClientCredentialStyle = ClientCredentialStyle.PostBody, // AuthorizationHeader doesn't work with mTLS
    Scope = "api1"
});
```

## Checklist

- DNS for `mtls.identity.example.com` and a server certificate that covers it
- Nginx always **overwrites or clears** `X-SSL-CERT` on both hosts
- `UseCertificateForwarding()` comes before authentication
- Forwarded headers are configured, so the issuer and alias URLs use `https` and the right host
- For local development without Nginx, use Kestrel with `ClientCertificateMode.AllowCertificate` and mkcert. On .NET 10, `mtls.localhost` resolves automatically.
