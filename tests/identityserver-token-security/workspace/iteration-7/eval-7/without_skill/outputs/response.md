# Certificate-bound tokens without certificate authentication

IdentityServer can bind tokens to a TLS client certificate (RFC 8705 §3) even when the client authenticates another way. Enable `AlwaysEmitConfirmationClaim`: whenever a client certificate is present on the connection, IdentityServer adds `cnf: { "x5t#S256": "<thumbprint>" }` to the access token.

## Host
```csharp
builder.Services.AddIdentityServer(options =>
{
    options.MutualTls.Enabled = true;
    options.MutualTls.ClientCertificateAuthenticationScheme = "Certificate";
    options.MutualTls.DomainName = "mtls";
    options.MutualTls.AlwaysEmitConfirmationClaim = true;
})
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

builder.Services.AddAuthentication()
    .AddCertificate("Certificate", o =>
    {
        o.AllowedCertificateTypes = CertificateTypes.All; // self-signed ok; only used for binding
        o.RevocationMode = X509RevocationMode.NoCheck;
    });

builder.WebHost.ConfigureKestrel(k =>
    k.ConfigureHttpsDefaults(h => h.ClientCertificateMode = ClientCertificateMode.AllowCertificate));
```
No `AddMutualTlsSecretValidators()` needed, since the cert isn't used for authentication.

## Client
```csharp
new Client
{
    ClientId = "hybrid_app",
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    ClientSecrets = { new Secret("hybrid_secret".Sha256()) },
    RedirectUris = { "https://hybrid.example.com/callback" },
    AllowedScopes = { "openid", "profile", "api1" }
}
```

## Client side
The client calls the token endpoint on the mTLS alias (`https://mtls.<host>/connect/token`) with its secret AND a TLS client certificate:
```csharp
var handler = new HttpClientHandler();
handler.ClientCertificates.Add(clientCert);
var http = new HttpClient(handler);
// token request with client_id/client_secret as usual
```
It must use the same certificate when calling the API.

## API side
Validate that the presented client cert's SHA-256 thumbprint (base64url) equals `cnf.x5t#S256` in the token, e.g. in `JwtBearerEvents.OnTokenValidated`, and reject on mismatch. Require client certs on the API host.
