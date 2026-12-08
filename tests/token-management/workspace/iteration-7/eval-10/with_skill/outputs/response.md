# Client assertions (`private_key_jwt`) with `IClientAssertionService`

## The CVE: get the audience right
**CVE-2025-27370 and CVE-2025-27371** happened because the assertion's `aud` was set to the **token endpoint URL**. The `aud` must be the authorization server's **issuer identifier**: exactly the `issuer` value from the discovery document, for example `https://sts.example.com`. Per RFC 10070, it must be the *only* audience value.

Also:
- Set the JWT header `typ` to `client-authentication+jwt`. This opts into strict audience validation (RFC 7523bis; IdentityServer `StrictClientAssertionAudienceValidation`).
- Don't use the token, PAR or introspection endpoint URL as the audience.
- Don't use SAML bearer assertions for client authentication.

## Implementation

```csharp
using Duende.AccessTokenManagement;
using Duende.IdentityModel;
using Duende.IdentityModel.Client;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

public sealed class JwtClientAssertionService(
    SigningCredentials signingCredentials,
    IConfiguration config) : IClientAssertionService
{
    public Task<ClientAssertion?> GetClientAssertionAsync(
        string? clientName = null,
        TokenRequestParameters? parameters = null)
    {
        var clientId = config["IdentityServer:ClientId"]!;
        var issuer = config["IdentityServer:Authority"]!; // must equal discovery "issuer"
        var now = DateTime.UtcNow;

        var descriptor = new SecurityTokenDescriptor
        {
            Issuer = clientId,
            // ✅ Issuer URL, NOT https://sts.example.com/connect/token
            Audience = issuer,
            IssuedAt = now,
            NotBefore = now,
            Expires = now.AddMinutes(1),
            SigningCredentials = signingCredentials,
            AdditionalHeaderClaims = new Dictionary<string, object>
            {
                [JwtClaimTypes.TokenType] = "client-authentication+jwt"
            },
            Claims = new Dictionary<string, object>
            {
                [JwtClaimTypes.Subject] = clientId,
                [JwtClaimTypes.JwtId] = Guid.NewGuid().ToString() // unique per assertion
            }
        };

        var jwt = new JsonWebTokenHandler().CreateToken(descriptor);

        return Task.FromResult<ClientAssertion?>(new ClientAssertion
        {
            Type = OidcConstants.ClientAssertionTypes.JwtBearer,
            Value = jwt
        });
    }
}
```

## Program.cs

```csharp
var builder = WebApplication.CreateBuilder(args);

// Private key loaded from Key Vault or a cert store. Never generate it at startup.
var jwk = new JsonWebKey(builder.Configuration["ClientAssertion:Jwk"]);
builder.Services.AddSingleton(new SigningCredentials(jwk, "PS256"));
builder.Services.AddSingleton<IClientAssertionService, JwtClientAssertionService>();

builder.Services.AddAuthentication(o =>
    {
        o.DefaultScheme = "cookie";
        o.DefaultChallengeScheme = "oidc";
    })
    .AddCookie("cookie", o =>
    {
        o.Events.OnSigningOut = async e => await e.HttpContext.RevokeRefreshTokenAsync();
    })
    .AddOpenIdConnect("oidc", o =>
    {
        o.Authority = "https://sts.example.com";
        o.ClientId = "webapp";
        // no ClientSecret: the library adds the client assertion to the code exchange (and PAR on .NET 9+)
        o.ResponseType = "code";
        o.Scope.Add("invoice");
        o.Scope.Add("offline_access");
        o.SaveTokens = true;
    });

// Refresh and revocation requests also use IClientAssertionService
builder.Services.AddOpenIdConnectAccessTokenManagement();

builder.Services.AddUserAccessTokenHttpClient("invoices",
    configureClient: c => c.BaseAddress = new Uri("https://api.example.com/invoices/"));

var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();

app.MapGet("/call-api", async (IHttpClientFactory f, CancellationToken ct) =>
    Results.Ok(await f.CreateClient("invoices").GetStringAsync("", ct))).RequireAuthorization();

app.Run();
```

Notes:
- For client credentials clients, register the same service. `clientName` tells you which client is being authenticated, so you can choose its key and `iss`/`sub`.
- On IdentityServer, register the public key as a `JsonWebKey` secret (`private_key_jwt`) and enable `StrictClientAssertionAudienceValidation`.
- Don't replace the OIDC `Events`. The library hooks into them to add the assertion; wrap any existing handlers instead.
- If the issuer comes from discovery, use `disco.Issuer`.
