# Certificate-bound tokens (mTLS) without certificate client authentication

`hybrid_app` keeps authenticating with its shared secret. It just has to present a TLS client certificate on the connection to the token endpoint, and IdentityServer puts that certificate's SHA-256 thumbprint into the access token:

```json
"cnf": { "x5t#S256": "bwcK0esc3ACC3DB2Y5_lESsXE8o9ltc05O89jdN-dg2" }
```

The key setting is **`MutualTls.AlwaysEmitConfirmationClaim = true`**. Without it, IdentityServer only adds `cnf` when the certificate was used for client authentication. mTLS token binding works in all editions.

## IdentityServer Program.cs

```csharp
using Microsoft.AspNetCore.Authentication.Certificate;
using Microsoft.AspNetCore.Server.Kestrel.Https;

var builder = WebApplication.CreateBuilder(args);

builder.WebHost.ConfigureKestrel(k =>
    k.ConfigureHttpsDefaults(h => h.ClientCertificateMode = ClientCertificateMode.AllowCertificate));

builder.Services.AddIdentityServer(options =>
    {
        options.MutualTls.Enabled = true;
        options.MutualTls.DomainName = "mtls";                 // mTLS endpoints on https://mtls.<host>
        options.MutualTls.ClientCertificateAuthenticationScheme = "Certificate";

        // Emit cnf whenever a client cert is on the channel, regardless of auth method
        options.MutualTls.AlwaysEmitConfirmationClaim = true;
    })
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);
    // No AddMutualTlsSecretValidators() needed: the cert isn't used to authenticate

builder.Services.AddAuthentication()
    .AddCertificate("Certificate", options =>
    {
        // Ephemeral, self-generated certs are fine: they're only used for binding
        options.AllowedCertificateTypes = CertificateTypes.SelfSigned;
    });

var app = builder.Build();
app.UseIdentityServer();
app.UseAuthorization();
app.Run();
```

## Client definition: just a shared secret

```csharp
new Client
{
    ClientId = "hybrid_app",
    AllowedGrantTypes = GrantTypes.Code,      // or ClientCredentials etc.
    RequirePkce = true,
    ClientSecrets = { new Secret("hybrid_secret".Sha256()) },
    RedirectUris = { "https://hybrid.example.com/signin-oidc" },
    AllowedScopes = { "openid", "profile", "api1" },
    AllowOfflineAccess = true
}
```

## Client: create a certificate on the fly and call the mTLS token endpoint

```csharp
static X509Certificate2 CreateClientCertificate(string name)
{
    var dn = new X500DistinguishedName($"CN={name}");
    using var rsa = RSA.Create(2048);
    var req = new CertificateRequest(dn, rsa, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
    req.CertificateExtensions.Add(new X509KeyUsageExtension(
        X509KeyUsageFlags.DigitalSignature | X509KeyUsageFlags.KeyEncipherment | X509KeyUsageFlags.DataEncipherment, false));
    req.CertificateExtensions.Add(new X509EnhancedKeyUsageExtension(
        new OidCollection { new Oid("1.3.6.1.5.5.7.3.2") }, false)); // client auth
    return req.CreateSelfSigned(DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddDays(10));
}

var cert = CreateClientCertificate("hybrid_app");
var handler = new SocketsHttpHandler();
handler.SslOptions.ClientCertificates = new X509CertificateCollection { cert };
var http = new HttpClient(handler);

var disco = await http.GetDiscoveryDocumentAsync("https://identity.example.com");
var response = await http.RequestAuthorizationCodeTokenAsync(new AuthorizationCodeTokenRequest
{
    Address = disco.MtlsEndpointAliases.TokenEndpoint,      // mTLS alias from discovery
    ClientId = "hybrid_app",
    ClientSecret = "hybrid_secret",
    ClientCredentialStyle = ClientCredentialStyle.PostBody, // not AuthorizationHeader
    Code = code,
    RedirectUri = "https://hybrid.example.com/signin-oidc",
    CodeVerifier = verifier
});
```

Use the **same certificate** (the same `HttpClient` handler) for API calls and refresh-token requests. Keep it for as long as the tokens bound to it are in use.

## API side

The API must also require the client certificate on TLS and compare its SHA-256 thumbprint (base64url) with `cnf.x5t#S256`:

```csharp
app.UseAuthentication();
app.UseConfirmationValidation(); // custom middleware comparing cnf to the TLS client cert
app.UseAuthorization();
```

If TLS is terminated at a reverse proxy, forward the client certificate (`AddCertificateForwarding` / `UseCertificateForwarding()`), and make sure the proxy strips any client-supplied certificate header.
