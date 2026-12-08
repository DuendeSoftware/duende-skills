# OIDC handler with mTLS (certificate-bound tokens)

The stock handler uses the discovery document's `token_endpoint`, and its `Backchannel` HttpClient has no client certificate. With mTLS (RFC 8705), IdentityServer advertises separate endpoints under `mtls_endpoint_aliases` (typically `https://mtls.identity.example.com/connect/token` or `https://identity.example.com/connect/mtls/token`). You need to:

1. Give the backchannel an `HttpClientHandler` with your client certificate.
2. Send the token request to the mTLS alias endpoint.
3. Authenticate the client with the certificate (`tls_client_auth` / `self_signed_tls_client_auth`) — i.e. send `client_id` but no secret, if the client is configured that way.

```csharp
using System.Security.Cryptography.X509Certificates;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authentication.OpenIdConnect;

var builder = WebApplication.CreateBuilder(args);

var clientCert = X509CertificateLoader.LoadPkcs12FromFile(
    builder.Configuration["Authentication:CertificatePath"]!,
    builder.Configuration["Authentication:CertificatePassword"]);

builder.Services.AddAuthentication(options =>
{
    options.DefaultScheme = CookieAuthenticationDefaults.AuthenticationScheme;
    options.DefaultChallengeScheme = OpenIdConnectDefaults.AuthenticationScheme;
})
.AddCookie()
.AddOpenIdConnect(options =>
{
    var auth = builder.Configuration.GetSection("Authentication");
    options.Authority = auth["Authority"];
    options.ClientId = auth["ClientId"];
    // no ClientSecret: client authenticates with the certificate
    options.ResponseType = "code";
    options.SaveTokens = true;
    options.MapInboundClaims = false;
    options.Scope.Add("profile");

    // 1. backchannel presents the client certificate
    var handler = new HttpClientHandler();
    handler.ClientCertificates.Add(clientCert);
    handler.ClientCertificateOptions = ClientCertificateOption.Manual;
    options.BackchannelHttpHandler = handler;

    options.Events = new OpenIdConnectEvents
    {
        // 2. use the mTLS token endpoint alias for the code exchange
        OnAuthorizationCodeReceived = context =>
        {
            context.TokenEndpointRequest!.ClientSecret = null;
            context.TokenEndpointRequest.ClientId = context.Options.ClientId;
            return Task.CompletedTask;
        }
    };
});

// Rewrite the token endpoint after discovery has loaded
builder.Services.AddOptions<OpenIdConnectOptions>(OpenIdConnectDefaults.AuthenticationScheme)
    .PostConfigure(options =>
    {
        options.Events.OnAuthorizationCodeReceived += async context =>
        {
            var config = await context.Options.ConfigurationManager!.GetConfigurationAsync(context.HttpContext.RequestAborted);
            // read mtls_endpoint_aliases.token_endpoint from discovery, fallback to known URL
            var mtlsToken = config.AdditionalData.TryGetValue("mtls_endpoint_aliases", out var aliases)
                && aliases is System.Text.Json.JsonElement el
                && el.TryGetProperty("token_endpoint", out var te)
                    ? te.GetString()
                    : "https://identity.example.com/connect/mtls/token";
            context.TokenEndpointRequest!.TokenEndpoint = mtlsToken;
        };
    });

builder.Services.AddAuthorization();

var app = builder.Build();
app.UseHttpsRedirection();
app.UseAuthentication();
app.UseAuthorization();
app.MapGet("/", () => "Hello World!").RequireAuthorization();
app.Run();
```

Simpler alternative: set `options.Configuration` / handle `OnRedirectToIdentityProvider` isn't needed; you can also just replace `TokenEndpoint` in a custom `IConfigurationManager`, or redeem the code yourself in `OnAuthorizationCodeReceived` using `Duende.IdentityModel`'s `RequestAuthorizationCodeTokenAsync` with an HttpClient that has the cert, then call `context.HandleCodeRedemption(accessToken, idToken)`.

Also:
- IdentityServer: enable `options.MutualTls.Enabled = true` (and domain/path for the mtls endpoints), configure the client with `ClientSecrets` of type `X509CertificateThumbprint` or `X509CertificateName`, and the host (Kestrel/reverse proxy) must request client certs on the mTLS endpoint.
- Access tokens will contain `cnf: { "x5t#S256": ... }`; when calling APIs use an HttpClient presenting the same certificate, and the API must validate the binding.
- Refresh token calls must also go to the mTLS endpoint with the cert.
