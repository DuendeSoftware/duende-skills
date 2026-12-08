# OIDC handler with mTLS (certificate-bound tokens, RFC 8705)

The stock handler has two gaps you need to close:
1. **No client certificate:** its back-channel `HttpClient` never presents a certificate. Fix this with `BackchannelHttpHandler` and a client certificate.
2. **Wrong endpoints:** it reads `token_endpoint` and the other endpoints from discovery. It ignores `mtls_endpoint_aliases`, so it calls the non-mTLS endpoints. Fix this with a custom `IConfigurationManager` that rewrites them to the mTLS aliases.

## MtlsConfigurationManager.cs

```csharp
using System.Text.Json;
using Microsoft.IdentityModel.Protocols;
using Microsoft.IdentityModel.Protocols.OpenIdConnect;

public sealed class MtlsConfigurationManager : IConfigurationManager<OpenIdConnectConfiguration>
{
    private readonly ConfigurationManager<OpenIdConnectConfiguration> _inner;

    public MtlsConfigurationManager(ConfigurationManager<OpenIdConnectConfiguration> inner) => _inner = inner;

    public async Task<OpenIdConnectConfiguration> GetConfigurationAsync(CancellationToken cancel)
    {
        var config = await _inner.GetConfigurationAsync(cancel);

        if (config.AdditionalData.TryGetValue("mtls_endpoint_aliases", out var raw)
            && raw is JsonElement aliases)
        {
            string? Get(string name) =>
                aliases.TryGetProperty(name, out var v) ? v.GetString() : null;

            config.TokenEndpoint = Get("token_endpoint") ?? config.TokenEndpoint;
            config.UserInfoEndpoint = Get("userinfo_endpoint") ?? config.UserInfoEndpoint;
            config.IntrospectionEndpoint = Get("introspection_endpoint") ?? config.IntrospectionEndpoint;
            config.DeviceAuthorizationEndpoint = Get("device_authorization_endpoint") ?? config.DeviceAuthorizationEndpoint;

            // .NET 9+ uses PAR automatically when it's advertised. Rewrite it too,
            // or the push goes to the non-mTLS endpoint and the certificate binding is lost.
            config.PushedAuthorizationRequestEndpoint =
                Get("pushed_authorization_request_endpoint") ?? config.PushedAuthorizationRequestEndpoint;

            // revocation has no typed property, so keep the mTLS value in AdditionalData
            if (Get("revocation_endpoint") is { } rev)
                config.AdditionalData["revocation_endpoint"] = rev;
        }

        return config;
    }

    public void RequestRefresh() => _inner.RequestRefresh();
}
```

## Program.cs

```csharp
using System.Net.Security;
using System.Security.Cryptography.X509Certificates;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.OpenIdConnect;
using Microsoft.IdentityModel.Protocols;
using Microsoft.IdentityModel.Protocols.OpenIdConnect;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

var clientCert = X509CertificateLoader.LoadPkcs12(
    File.ReadAllBytes(builder.Configuration["Mtls:CertificatePath"]!),
    builder.Configuration["Mtls:CertificatePassword"]);

builder.Services.AddAuthentication(options =>
{
    options.DefaultScheme = CookieAuthenticationDefaults.AuthenticationScheme;
    options.DefaultChallengeScheme = OpenIdConnectDefaults.AuthenticationScheme;
})
.AddCookie(o => o.Cookie.SameSite = SameSiteMode.Lax)
.AddOpenIdConnect(OpenIdConnectDefaults.AuthenticationScheme, options =>
{
    options.Authority = "https://identity.example.com";
    options.ClientId = "web.app";
    // No ClientSecret: the certificate authenticates the client (tls_client_auth / self_signed_tls_client_auth)
    options.ResponseType = "code";
    options.Scope.Clear();
    options.Scope.Add("openid");
    options.Scope.Add("profile");
    options.Scope.Add("api1");
    options.SaveTokens = true;
    options.MapInboundClaims = false;
    options.TokenValidationParameters = new TokenValidationParameters
    {
        NameClaimType = "name",
        RoleClaimType = "role"
    };

    // 1. Present the client certificate on every back-channel call (PAR, token, userinfo)
    var mtlsHandler = new SocketsHttpHandler
    {
        SslOptions = new SslClientAuthenticationOptions
        {
            ClientCertificates = new X509CertificateCollection { clientCert }
        }
    };
    options.BackchannelHttpHandler = mtlsHandler;

    // 2. Rewrite discovery endpoints to the mtls_endpoint_aliases
    options.ConfigurationManager = new MtlsConfigurationManager(
        new ConfigurationManager<OpenIdConnectConfiguration>(
            $"{options.Authority}/.well-known/openid-configuration",
            new OpenIdConnectConfigurationRetriever(),
            new HttpDocumentRetriever(new HttpClient(mtlsHandler, disposeHandler: false)) { RequireHttps = true }));
});

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!").RequireAuthorization();

app.Run();
```

## Notes
- **Setting `ConfigurationManager` yourself:** the handler then skips building its own. Use the full discovery URL.
- **PAR on .NET 9+:** if you don't rewrite `pushed_authorization_request_endpoint`, the pushed request goes to the non-mTLS endpoint. Client authentication and certificate binding then fail, even though the token call is correct.
- **Calling APIs:** certificate-bound access tokens (the `cnf` claim holds `x5t#S256`) must be sent to the API over a connection that presents the **same** certificate. Configure the `HttpClient` you use for API calls with that certificate. Duende.AccessTokenManagement can handle this, and refresh-token calls also need the mTLS token endpoint.
- **IdentityServer side:**
  - **Enable mTLS:** turn it on with `options.MutualTls.Enabled = true`, and use a domain or path for the aliases.
  - **Client:** give the client a `ClientSecrets` entry of type `X509CertificateThumbprint` or `X509CertificateName`.
  - **TLS:** the server's TLS layer must ask for client certificates on the mTLS host.
- **Certificate storage:** keep the certificate in a secure store (key vault or certificate store), not in a plain file.
