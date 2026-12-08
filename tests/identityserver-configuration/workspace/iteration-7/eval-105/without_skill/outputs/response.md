# Confidential client with `private_key_jwt`

The client signs a JWT client assertion with its private key, and IdentityServer validates it with the client's public certificate. No shared secret is involved.

## Server (Program.cs)
```csharp
using System.Security.Cryptography.X509Certificates;
using Duende.IdentityServer;
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

// public cert only (.cer), no private key on the server side
var clientCert = X509CertificateLoader.LoadCertificateFromFile("certs/webapp-client.cer");

var clients = new[]
{
    new Client
    {
        ClientId = "webapp",
        ClientName = "Web App",
        AllowedGrantTypes = GrantTypes.Code,
        RequirePkce = true,
        ClientSecrets =
        {
            new Secret
            {
                Type = IdentityServerConstants.SecretTypes.X509CertificateBase64,
                Value = Convert.ToBase64String(clientCert.Export(X509ContentType.Cert))
            }
            // alternatively a JWK:
            // new Secret { Type = IdentityServerConstants.SecretTypes.JsonWebKey, Value = jwkJson }
        },
        RedirectUris = { "https://webapp.example.com/signin-oidc" },
        PostLogoutRedirectUris = { "https://webapp.example.com/signout-callback-oidc" },
        FrontChannelLogoutUri = "https://webapp.example.com/signout-oidc",
        AllowOfflineAccess = true,
        AllowedScopes = { "openid", "profile" }
    }
};

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(new IdentityResource[]
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    })
    .AddInMemoryClients(clients)
    .AddJwtBearerClientAuthentication(); // enables private_key_jwt validation

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

`AddJwtBearerClientAuthentication()` registers the secret parser and validator for `client_assertion_type=urn:ietf:params:oauth:client-assertion-type:jwt-bearer`. IdentityServer checks the signature, `iss`/`sub` = client id, `aud` = IdentityServer issuer/token endpoint, expiry, and `jti` replay.

## Client web app (https://webapp.example.com)
Load the certificate **with the private key** (from a store or Key Vault) and create the assertion when the code is redeemed:

```csharp
builder.Services.AddAuthentication(o =>
    {
        o.DefaultScheme = "cookie";
        o.DefaultChallengeScheme = "oidc";
    })
    .AddCookie("cookie")
    .AddOpenIdConnect("oidc", o =>
    {
        o.Authority = "https://identity.example.com";
        o.ClientId = "webapp";
        o.ResponseType = "code";
        o.UsePkce = true;
        o.SaveTokens = true;
        o.Scope.Add("offline_access");

        o.Events.OnAuthorizationCodeReceived = ctx =>
        {
            ctx.TokenEndpointRequest!.ClientAssertionType =
                "urn:ietf:params:oauth:client-assertion-type:jwt-bearer";
            ctx.TokenEndpointRequest.ClientAssertion = CreateAssertion(
                "webapp", ctx.Options.Configuration!.TokenEndpoint, signingCert);
            return Task.CompletedTask;
        };
    });

static string CreateAssertion(string clientId, string audience, X509Certificate2 cert)
{
    var now = DateTime.UtcNow;
    var token = new System.IdentityModel.Tokens.Jwt.JwtSecurityToken(
        clientId, audience,
        new[]
        {
            new System.Security.Claims.Claim("sub", clientId),
            new System.Security.Claims.Claim("jti", Guid.NewGuid().ToString()),
            new System.Security.Claims.Claim("iat", new DateTimeOffset(now).ToUnixTimeSeconds().ToString(),
                System.Security.Claims.ClaimValueTypes.Integer64)
        },
        now, now.AddMinutes(1),
        new Microsoft.IdentityModel.Tokens.SigningCredentials(
            new Microsoft.IdentityModel.Tokens.X509SecurityKey(cert), "RS256"));
    return new System.IdentityModel.Tokens.Jwt.JwtSecurityTokenHandler().WriteToken(token);
}
```

Use Duende.AccessTokenManagement (`IClientAssertionService`) to also sign assertions for refresh token requests automatically.
