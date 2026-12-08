# FAPI 2.0 Security Profile with IdentityServer

FAPI 2.0 requires: authorization code flow only, PKCE (S256), PAR, sender-constrained tokens (DPoP or mTLS), confidential clients with `private_key_jwt` or mTLS auth (no shared secrets), PS256/ES256 signing, `iss` in the authorization response, short-lived codes, exact redirect URIs, no refresh token rotation required but sender-bound.

## Host configuration
```csharp
builder.Services.AddIdentityServer(options =>
{
    // PAR mandatory
    options.PushedAuthorization.Required = true;
    options.PushedAuthorization.Lifetime = 60;

    // RFC 9207 iss in authorize response
    options.EmitIssuerIdentificationResponseParameter = true;

    // Only strong algorithms
    options.AllowedJwtAlgorithms = ["PS256", "ES256"];
    options.SupportedClientAssertionSigningAlgorithms = ["PS256", "ES256"];
    options.SupportedRequestObjectSigningAlgorithms = ["PS256", "ES256"];

    // private_key_jwt audience must be the issuer (RFC 7523bis / FAPI 2.0)
    options.Preview.StrictClientAssertionAudienceValidation = true;

    // DPoP
    options.DPoP.ProofTokenValidityDuration = TimeSpan.FromSeconds(60);

    options.KeyManagement.SigningAlgorithms =
    [
        new SigningAlgorithmOptions(SecurityAlgorithms.RsaSsaPssSha256),
        new SigningAlgorithmOptions(SecurityAlgorithms.EcdsaSha256)
    ];
})
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    .AddJwtBearerClientAuthentication();   // private_key_jwt
```

## FAPI 2.0 client
```csharp
new Client
{
    ClientId = "open_banking_client",
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    AllowPlainTextPkce = false,
    RequireClientSecret = true,

    ClientSecrets =
    {
        new Secret
        {
            Type = IdentityServerConstants.SecretTypes.JsonWebKey,
            Value = """{"kty":"EC","crv":"P-256","x":"...","y":"...","kid":"obc-1","alg":"ES256"}"""
        }
    },

    RedirectUris = { "https://tpp.example.com/callback" },
    AllowedScopes = { "openid", "profile", "accounts" },

    RequirePushedAuthorization = true,
    RequireDPoP = true,
    DPoPValidationMode = DPoPTokenExpirationValidationMode.Nonce,

    AuthorizationCodeLifetime = 60,
    AccessTokenLifetime = 300,
    AllowOfflineAccess = true,
    RefreshTokenUsage = TokenUsage.OneTimeOnly,

    RequireConsent = true,
    AllowAccessTokensViaBrowser = false,
    RequireRequestObject = false // optional with PAR in FAPI 2.0
}
```
Also add the `accounts` scope as an `ApiScope`.

## API side
Validate DPoP proofs (Duende.AspNetCore.Authentication.JwtBearer, `ConfigureDPoPTokensForScheme` with `DPoPMode.DPoPOnly`), and use a distributed cache for replay detection.

## Other requirements
- TLS 1.2+ with FAPI cipher suites; HSTS.
- Remove shared-secret, implicit, and ROPC clients from the FAPI realm.
- Test against the OpenID Foundation FAPI 2.0 conformance suite.
