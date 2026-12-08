# FAPI 2.0 Security Profile: IdentityServer + client (auth code + DPoP + PAR)

FAPI 2.0 support needs IdentityServer ≥ 7.3 (you're on 8.0). DPoP needs Standard or Advanced. The FAPI 2.0 conformance report is a licensed entitlement (see the pricing page). Configuration alone doesn't make a deployment compliant: run the OpenID FAPI conformance suite against it.

## FAPI 2.0 checklist

- Confidential clients only, authenticated with **private_key_jwt** (or mTLS); no shared secrets
- Sender-constrained tokens: **DPoP** (or mTLS)
- **PAR required**, **PKCE (S256) required**
- Authorization code lifetime ≤ 60 s
- JWT validation clock skew of 10 s
- Only PS256/ES256 (PS*/ES*) algorithms; no RS256
- Client assertion `aud` = issuer (string) with `typ: client-authentication+jwt` (RFC 10070), enforced strictly
- Refresh tokens: `ReUse` (no rotation), sender-constrained
- DPoP server nonces
- No ROPC/implicit, exact redirect URIs. 303 redirects from POST endpoints are automatic in v8.

## Program.cs

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Configuration;
using Duende.IdentityServer.Models;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

string[] fapiAlgs =
[
    SecurityAlgorithms.RsaSsaPssSha256, SecurityAlgorithms.RsaSsaPssSha384, SecurityAlgorithms.RsaSsaPssSha512,
    SecurityAlgorithms.EcdsaSha256,     SecurityAlgorithms.EcdsaSha384,     SecurityAlgorithms.EcdsaSha512
];

builder.Services.AddIdentityServer(opt =>
    {
        // Token signing: PS256 (and ES256) instead of the RS256 default
        opt.KeyManagement.SigningAlgorithms.Clear();
        opt.KeyManagement.SigningAlgorithms.Add(new SigningAlgorithmOptions(SecurityAlgorithms.RsaSsaPssSha256));
        opt.KeyManagement.SigningAlgorithms.Add(new SigningAlgorithmOptions(SecurityAlgorithms.EcdsaSha256));

        // Allowed algorithms for incoming JWTs
        opt.DPoP.SupportedDPoPSigningAlgorithms = fapiAlgs;
        opt.SupportedClientAssertionSigningAlgorithms = fapiAlgs;
        opt.SupportedRequestObjectSigningAlgorithms = fapiAlgs;

        // FAPI 2.0 clock skew
        opt.JwtValidationClockSkew = TimeSpan.FromSeconds(10);

        // RFC 10070: client assertion aud must be the issuer, typ client-authentication+jwt
        opt.StrictClientAssertionAudienceValidation = true;

        // PAR for everyone
        opt.PushedAuthorization.Required = true;
        opt.PushedAuthorization.Lifetime = 60;
        opt.PushedAuthorization.AllowUnregisteredPushedRedirectUris = false;
    })
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    .AddJwtBearerClientAuthentication(); // private_key_jwt

var app = builder.Build();

app.UseIdentityServer();
app.UseAuthorization();

app.Run();
```

Automatic key management (needed for `KeyManagement.SigningAlgorithms`) is included in Advanced, or available as an add-on for Standard. Otherwise, add static PS256/ES256 signing credentials.

## FAPI 2.0 client

```csharp
new Client
{
    ClientId = "open_banking_app",
    ClientName = "Open Banking App",

    AllowedGrantTypes = GrantTypes.Code,
    RequireClientSecret = true,          // confidential client
    RequirePkce = true,
    AllowPlainTextPkce = false,

    // private_key_jwt: register the client's PUBLIC key only
    ClientSecrets =
    [
        new Secret
        {
            Type = IdentityServerConstants.SecretTypes.JsonWebKey,
            Value = """{"kty":"EC","crv":"P-256","kid":"obapp-1","x":"...","y":"..."}"""
        }
    ],

    RedirectUris = [ "https://bank-client.example.com/signin-oidc" ],
    PostLogoutRedirectUris = [ "https://bank-client.example.com/signout-callback-oidc" ],

    AllowedScopes = [ "openid", "profile", "accounts", "payments" ],
    AllowOfflineAccess = true,

    // Sender-constrained tokens with DPoP + server nonce
    RequireDPoP = true,
    DPoPValidationMode = DPoPTokenExpirationValidationMode.Nonce,
    DPoPClockSkew = TimeSpan.FromSeconds(10),

    // PAR
    RequirePushedAuthorization = true,
    PushedAuthorizationLifetime = 60,

    // Short-lived codes and tokens
    AuthorizationCodeLifetime = 60,
    AccessTokenLifetime = 300,

    // Refresh tokens: reuse, sliding
    RefreshTokenUsage = TokenUsage.ReUse,
    RefreshTokenExpiration = TokenExpiration.Sliding,

    RequireConsent = true,
    AllowedIdentityTokenSigningAlgorithms = [ SecurityAlgorithms.RsaSsaPssSha256, SecurityAlgorithms.EcdsaSha256 ]
}
```

Remove or harden clients that don't meet FAPI 2.0: the existing `web_app` uses a shared secret and `machine_client` isn't sender-constrained. Run them on a separate, non-FAPI IdentityServer, or upgrade them.

## Client app (ASP.NET Core)

- OIDC handler: `PushedAuthorizationBehavior = PushedAuthorizationBehavior.Require`, `UsePkce = true`.
- private_key_jwt: create the `client_assertion` with **`aud` = issuer (as a string)** and the header **`typ: client-authentication+jwt`**, signed with PS256/ES256. Use it at both the PAR and token endpoints.
- DPoP: `Duende.AccessTokenManagement.OpenIdConnect` with `options.DPoPJsonWebKey = <private JWK>`. It handles nonce retries.

## Resource server

```csharp
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.Authority = "https://identity.example.com";
        options.Audience = "urn:banking-api";
        options.MapInboundClaims = false;
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];
        options.TokenValidationParameters.ValidAlgorithms = fapiAlgs;
    });

builder.Services.ConfigureDPoPTokensForScheme(JwtBearerDefaults.AuthenticationScheme, dpop =>
{
    dpop.ProofTokenValidationParameters.ValidAlgorithms = fapiAlgs;
    dpop.ProofTokenExpirationMode = DPoPProofExpirationMode.Nonce;
});
builder.Services.AddKeyedHybridCache(ServiceProviderKeys.ProofTokenReplayHybridCache);
builder.Services.AddStackExchangeRedisCache(o => o.Configuration = "redis:6379"); // multi-instance
```

Package: `Duende.AspNetCore.Authentication.JwtBearer`. If you use nonces across instances, share Data Protection keys between them.
