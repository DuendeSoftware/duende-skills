# Client assertions with IClientAssertionService

The CVE (Duende.AccessTokenManagement / IdentityServer advisory, 2025) concerned the `aud` of client assertions: they must be audienced to the **authorization server's issuer** (not just any endpoint chosen by an attacker-influenced value), per the updated RFC 7523bis / OpenID guidance. Use the issuer identifier as the sole `aud` (a string, not an array), and use the `typ` header `client-authentication+jwt`.

```csharp
using Duende.AccessTokenManagement;
using Duende.IdentityModel;
using Duende.IdentityModel.Client;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

public class ClientAssertionService(IConfiguration config) : IClientAssertionService
{
    private readonly SigningCredentials _creds = new(
        new JsonWebKey(config["ClientAssertion:Jwk"]!), "PS256");

    public Task<ClientAssertion?> GetClientAssertionAsync(
        ClientCredentialsClientName? clientName = null,
        TokenRequestParameters? parameters = null,
        CancellationToken ct = default)
    {
        var issuer = "https://sts.example.com"; // the AS issuer, NOT the token endpoint URL
        var now = DateTime.UtcNow;

        var descriptor = new SecurityTokenDescriptor
        {
            Issuer = "webapp",
            Audience = issuer,
            IssuedAt = now,
            NotBefore = now,
            Expires = now.AddMinutes(1),
            SigningCredentials = _creds,
            TokenType = "client-authentication+jwt",
            Claims = new Dictionary<string, object>
            {
                [JwtClaimTypes.Subject] = "webapp",
                [JwtClaimTypes.JwtId] = Guid.NewGuid().ToString()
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

Program.cs:

```csharp
builder.Services.AddAuthentication(o => { o.DefaultScheme = "cookie"; o.DefaultChallengeScheme = "oidc"; })
    .AddCookie("cookie")
    .AddOpenIdConnect("oidc", o =>
    {
        o.Authority = "https://sts.example.com";
        o.ClientId = "webapp";
        // no ClientSecret
        o.ResponseType = "code";
        o.Scope.Add("invoice");
        o.Scope.Add("offline_access");
        o.SaveTokens = true;
        o.Events.OnAuthorizationCodeReceived = async ctx =>
        {
            var svc = ctx.HttpContext.RequestServices.GetRequiredService<IClientAssertionService>();
            var a = await svc.GetClientAssertionAsync();
            ctx.TokenEndpointRequest!.ClientAssertionType = a!.Type;
            ctx.TokenEndpointRequest.ClientAssertion = a.Value;
        };
    });

builder.Services.AddTransient<IClientAssertionService, ClientAssertionService>();
builder.Services.AddOpenIdConnectAccessTokenManagement();
builder.Services.AddHttpClient("invoices", c => c.BaseAddress = new Uri("https://api.example.com/invoices/"))
    .AddUserAccessTokenHandler();
```

The library calls `IClientAssertionService` for refresh and client credentials requests automatically. Keep assertions short-lived with a unique `jti`; upgrade to the patched package versions.
