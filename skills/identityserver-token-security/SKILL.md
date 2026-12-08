---
name: identityserver-token-security
description: Advanced token security features in Duende IdentityServer including DPoP, mTLS certificate binding, Pushed Authorization Requests (PAR), JWT Secured Authorization Requests (JAR), and FAPI 2.0 compliance configuration.
invocable: false
---

# Advanced Token Security (DPoP, mTLS, PAR, JAR, FAPI)

## When to Use This Skill

- Implementing Proof-of-Possession (PoP) tokens with DPoP or mTLS
- Configuring Pushed Authorization Requests (PAR) for front-channel parameter security
- Setting up JWT Secured Authorization Requests (JAR) for tamperproof authorize requests
- Building FAPI 2.0 compliant authorization servers
- Configuring `private_key_jwt` client assertions (strict RFC 10070 audience validation, max assertion lifetime)
- Signing tokens with post-quantum ML-DSA
- Choosing between DPoP and mTLS for sender-constrained tokens
- Configuring APIs to validate proof-of-possession tokens
- Meeting regulatory or industry security requirements (open banking, e-health, e-government)

Docs:
- DPoP / PoP: https://docs.duendesoftware.com/identityserver/tokens/pop/
- mTLS: https://docs.duendesoftware.com/identityserver/tokens/mtls-setup/
- PAR: https://docs.duendesoftware.com/identityserver/tokens/par/
- JAR: https://docs.duendesoftware.com/identityserver/tokens/jar/
- Client authentication: https://docs.duendesoftware.com/identityserver/tokens/client-authentication/
- FAPI 2.0: https://docs.duendesoftware.com/identityserver/tokens/fapi-2-0-specification/
- DPoP in APIs: https://docs.duendesoftware.com/identityserver/apis/aspnetcore/confirmation/
- Options (v8): https://docs.duendesoftware.com/identityserver/reference/v8/options/

## Proof-of-Possession Tokens: Why They Matter

Default OAuth access tokens are **bearer tokens** -- anyone who possesses the token can use it. If a token leaks, a malicious third party can impersonate the client/user.

**Proof-of-Possession (PoP) tokens** are cryptographically bound to the client that requested them via the `cnf` (confirmation) claim:

```json
{
  "iss": "https://identity.example.com",
  "aud": "urn:api",
  "client_id": "web_app",
  "sub": "88421113",
  "cnf": "confirmation_method"
}
```

When using reference tokens, the `cnf` claim is returned from the introspection endpoint.

## DPoP vs mTLS: Decision Matrix

| Factor                    | DPoP                               | mTLS                                               |
| ------------------------- | ---------------------------------- | -------------------------------------------------- |
| **Edition required**      | Standard, Advanced (Enterprise legacy) | Lite and up (token binding)                    |
| **Minimum version**       | 6.3                                | All versions                                       |
| **Key management**        | Application-layer JWK (dynamic)    | X.509 certificate (TLS layer)                      |
| **Infrastructure**        | No TLS changes needed              | Requires TLS client certificate infrastructure     |
| **Deployment complexity** | Lower                              | Higher (certificate distribution, renewal)         |
| **Protocol layer**        | HTTP headers (`DPoP` header)       | TLS channel                                        |
| **Public clients**        | Supported (mobile/SPA)             | Harder for public clients                          |
| **FAPI 2.0**              | Accepted                           | Accepted                                           |
| **Replay protection**     | Nonce mechanism + `iat` validation | TLS channel binding                                |
| **Recommendation**        | Start here for most use cases      | When TLS infrastructure already exists             |

## Mutual TLS (mTLS)

### How It Works

IdentityServer embeds the SHA-256 thumbprint of the client's X.509 certificate into the access token via the `cnf` claim:

```json
{
  "cnf": { "x5t#S256": "bwcK0esc3ACC3DB2Y5_lESsXE8o9ltc05O89jdN-dg2" }
}
```

The client must use the same certificate when calling APIs. APIs validate the `cnf` claim against the TLS client certificate thumbprint.

### mTLS for Client Authentication

Configure IdentityServer to accept client certificates:

```csharp
// Program.cs
var idsvrBuilder = builder.Services.AddIdentityServer(options =>
{
    options.MutualTls.Enabled = true;
    options.MutualTls.DomainName = "mtls"; // mTLS endpoints on mtls subdomain
    options.MutualTls.ClientCertificateAuthenticationScheme = "Certificate";
});

idsvrBuilder.AddMutualTlsSecretValidators();

builder.Services.AddAuthentication()
    .AddCertificate("Certificate", options =>
    {
        options.AllowedCertificateTypes = CertificateTypes.SelfSigned;
        options.ValidateCertificateUse = true;
    });
```

Configure the client with certificate-based secrets:

```csharp
new Client
{
    ClientId = "mtls.client",
    AllowedGrantTypes = GrantTypes.ClientCredentials,
    AllowedScopes = { "api1" },
    ClientSecrets =
    {
        // PKI-based (by distinguished name)
        new Secret(@"CN=client, OU=production, O=company", "client.dn")
        {
            Type = SecretTypes.X509CertificateName
        },
        // Self-issued (by thumbprint)
        new Secret("bca0d040847f843c5ee0fa6eb494837470155868", "mtls.tb")
        {
            Type = SecretTypes.X509CertificateThumbprint
        }
    }
}
```

Use `SecretTypes.X509CertificateName` for PKI/chained certificates (matched by distinguished name) and `SecretTypes.X509CertificateThumbprint` for self-issued certificates (matched by thumbprint).

### mTLS Endpoint URL Strategies

`options.MutualTls.DomainName` controls where the mTLS-protected endpoints live:

| `DomainName` value | Endpoint layout             | Example                                  |
| ------------------ | --------------------------- | ---------------------------------------- |
| `null` / empty     | Path-based on the main host | `https://host/connect/mtls/token`        |
| `"mtls"`           | Sub-domain                  | `https://mtls.host/connect/token`        |
| full domain        | Separate dedicated domain   | `https://mtls.example.com/connect/token` |

The mTLS endpoint URLs are published in discovery under `mtls_endpoint_aliases`. Clients must read them from there rather than the standard endpoints:

```csharp
var tokenEndpoint = disco.MtlsEndpointAliases?.TokenEndpoint;
```

### mTLS Deployment: Kestrel (dev) vs Reverse Proxy (production)

**Development — Kestrel terminates TLS directly.** Use `mkcert` to create a locally-trusted CA (the private key stays on your machine, unlike shared sample certificates that ship public private keys). Accept — but don't require — client certificates; IdentityServer's mTLS middleware enforces them on the mTLS endpoint:

```csharp
builder.WebHost.ConfigureKestrel(kestrel =>
{
    kestrel.ConfigureHttpsDefaults(https =>
    {
        // Accept but do not require; the mTLS endpoint enforces the certificate
        https.ClientCertificateMode = ClientCertificateMode.AllowCertificate;
    });
});
```

> On .NET 10, Kestrel auto-resolves `*.localhost` sub-domains, so the `mtls.localhost` sub-domain strategy works locally with no hosts-file entry.

**Production — a reverse proxy terminates TLS** and forwards the client certificate to Kestrel via a request header. Kestrel itself does not negotiate the certificate (`ClientCertificateMode.NoCertificate`); use certificate forwarding:

```csharp
// Kestrel: the proxy terminates TLS, so Kestrel never asks for a certificate
builder.WebHost.ConfigureKestrel(k =>
    k.ConfigureHttpsDefaults(h => h.ClientCertificateMode = ClientCertificateMode.NoCertificate));

builder.Services.AddCertificateForwarding(options =>
{
    options.CertificateHeader = "X-SSL-CERT"; // match your proxy
    options.HeaderConverter = headerValue =>
    {
        if (string.IsNullOrWhiteSpace(headerValue)) return null!;
        // e.g. Nginx sends URL-encoded PEM; IIS sends base64 DER — decode accordingly
        var pem = Uri.UnescapeDataString(headerValue);
        return X509Certificate2.CreateFromPem(pem);
    };
});

builder.Services.AddAuthentication()
    .AddCertificate("Certificate", options =>
    {
        // Production PKI certificates are chained, not self-signed
        options.AllowedCertificateTypes = CertificateTypes.Chained;
    });

// ...
app.UseCertificateForwarding(); // MUST come before UseAuthentication()
app.UseAuthentication();
app.UseAuthorization();
```

Proxy header conventions:

| Proxy  | Header             | Value format                                 |
| ------ | ------------------ | -------------------------------------------- |
| IIS    | `X-ARR-ClientCert` | base64 DER                                   |
| Nginx  | `X-SSL-CERT`       | `$ssl_client_escaped_cert` (URL-encoded PEM) |
| Apache | `X-SSL-CERT`       | `%{SSL_CLIENT_CERT}s` (PEM)                  |

> **Security:** the proxy must strip or overwrite the certificate header on all inbound requests so a client cannot spoof a certificate by sending the header directly.

### mTLS without Client Authentication

You can bind tokens to a client certificate without using the certificate for client authentication. This works with any authentication method, including public clients:

```csharp
// Program.cs
var idsvrBuilder = builder.Services.AddIdentityServer(options =>
{
    options.MutualTls.AlwaysEmitConfirmationClaim = true;
});
```

The client creates a certificate on the fly and uses it to establish the TLS channel:

```csharp
static X509Certificate2 CreateClientCertificate(string name)
{
    X500DistinguishedName distinguishedName = new X500DistinguishedName($"CN={name}");

    using (RSA rsa = RSA.Create(2048))
    {
        var request = new CertificateRequest(distinguishedName, rsa, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        request.CertificateExtensions.Add(
            new X509KeyUsageExtension(
                X509KeyUsageFlags.DataEncipherment |
                X509KeyUsageFlags.KeyEncipherment |
                X509KeyUsageFlags.DigitalSignature, false));
        request.CertificateExtensions.Add(
            new X509EnhancedKeyUsageExtension(
                new OidCollection { new Oid("1.3.6.1.5.5.7.3.2") }, false));

        return request.CreateSelfSigned(
            new DateTimeOffset(DateTime.UtcNow.AddDays(-1)),
            new DateTimeOffset(DateTime.UtcNow.AddDays(10)));
    }
}
```

### .NET Client Requesting mTLS Token

```csharp
static async Task<TokenResponse> RequestTokenAsync()
{
    var handler = new SocketsHttpHandler();
    var cert = new X509Certificate2("client.p12", "password");
    handler.SslOptions.ClientCertificates = new X509CertificateCollection { cert };

    var client = new HttpClient(handler);

    var disco = await client.GetDiscoveryDocumentAsync(Constants.Authority);
    if (disco.IsError) throw new Exception(disco.Error);

    var response = await client.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
    {
        Address = disco.MtlsEndpointAliases.TokenEndpoint,
        ClientCredentialStyle = ClientCredentialStyle.PostBody,
        ClientId = "mtls.client",
        Scope = "api1"
    });

    if (response.IsError) throw new Exception(response.Error);
    return response;
}
```

### Validating mTLS in APIs

Add custom middleware to compare the `cnf` claim against the TLS client certificate:

```csharp
// API middleware pipeline
app.UseAuthentication();
app.UseConfirmationValidation(); // custom middleware
app.UseAuthorization();
```

The middleware validates the `x5t#S256` value in the `cnf` claim against the SHA-256 thumbprint of the client certificate on the TLS channel.

## DPoP (Demonstrating Proof-of-Possession at the Application Layer)

**Version:** >= 6.3 (Standard, Advanced, Custom; Enterprise legacy)

DPoP binds an asymmetric key (stored as a JWK) to an access token via the `cnf` claim:

```json
{
  "cnf": {
    "jkt": "JGSVlE73oKtQQI1dypYg8_JNat0xJjsQNyOI5oxaZf4"
  }
}
```

The client proves possession of the private key by sending a signed JWT (proof token) via the `DPoP` HTTP header on every request.

### Enabling DPoP in IdentityServer

DPoP can be used dynamically with no server configuration, or enforced per-client:

```csharp
new Client
{
    ClientId = "dpop_client",
    RequireDPoP = true,

    // Optional: control DPoP proof token expiration validation
    // DPoPValidationMode = DPoPTokenExpirationValidationMode.Iat (default)
    // DPoPClockSkew = TimeSpan.FromMinutes(5) (default)
}
```

### Client-Side DPoP Configuration

Use `Duende.AccessTokenManagement` for automatic DPoP proof token handling.

**Client credentials flow:**

```csharp
// Program.cs
builder.Services.AddClientCredentialsTokenManagement()
    .AddClient("demo_dpop_client", client =>
    {
        client.TokenEndpoint = "https://identity.example.com/connect/token";
        client.DPoPJsonWebKey = "..."; // JWK string
    });
```

**Authorization code flow:**

```csharp
// Program.cs
builder.Services.AddAuthentication(...)
    .AddCookie("cookie", ...)
    .AddOpenIdConnect("oidc", ...);

builder.Services.AddOpenIdConnectAccessTokenManagement(options =>
{
    options.DPoPJsonWebKey = "..."; // JWK string
});
```

### Creating a DPoP JWK

```csharp
var rsaKey = new RsaSecurityKey(RSA.Create(2048));
var jsonWebKey = JsonWebKeyConverter.ConvertFromSecurityKey(rsaKey);
jsonWebKey.Alg = "PS256";
string jwk = JsonSerializer.Serialize(jsonWebKey);
```

The `DPoPJsonWebKey` is a critical secret. If lost, tokens bound to it cannot be used. If leaked, the security benefits of DPoP are lost.

### DPoP Client Settings

`RequireDPoP` (default `false`), `DPoPValidationMode` (default `DPoPTokenExpirationValidationMode.Iat`; also supports the server nonce) and `DPoPClockSkew` (default 5 minutes). Full list: [Client model reference (v8)](https://docs.duendesoftware.com/identityserver/reference/v8/models/client/).

### Validating DPoP in APIs

Install the DPoP validation package:

```bash
dotnet add package Duende.AspNetCore.Authentication.JwtBearer
```

Configure JWT bearer with DPoP:

```csharp
// API Program.cs
builder.Services.AddAuthentication("token")
    .AddJwtBearer("token", options =>
    {
        options.Authority = Constants.Authority;
        options.TokenValidationParameters.ValidateAudience = false;
        options.MapInboundClaims = false;
        options.TokenValidationParameters.ValidTypes = new[] { "at+jwt" };
    });

// Extend with DPoP processing and validation
builder.Services.ConfigureDPoPTokensForScheme("token", options =>
{
    options.AllowBearerTokens = false;                                   // default
    options.ProofTokenExpirationMode = DPoPProofExpirationMode.IssuedAt; // default
});

// Replay detection (enabled by default) needs a KEYED HybridCache
builder.Services.AddKeyedHybridCache(ServiceProviderKeys.ProofTokenReplayHybridCache);

// Multi-instance: also register an IDistributedCache (e.g. AddStackExchangeRedisCache) as HybridCache L2
```

DPoP replay detection is **on by default** and uses a **keyed `HybridCache`** (key `ServiceProviderKeys.ProofTokenReplayHybridCache`), not `IDistributedCache` directly. If it's enabled and the keyed cache isn't registered, an `InvalidOperationException` is thrown when a proof is validated. `HybridCache` is in-memory by default and uses a registered `IDistributedCache` (e.g. Redis) as second level: register one when the API runs on multiple instances so replays are detected across instances. Disable with `EnableReplayDetection = false` only if you don't need it.

#### `DPoPOptions` (per auth scheme: `Configure<DPoPOptions>("token", ...)`)

Key `DPoPOptions` (per auth scheme; full list in the [DPoP options reference](https://docs.duendesoftware.com/identityserver/apis/aspnetcore/dpop-options/)):

- `AllowBearerTokens` (default `false`): `true` accepts Bearer and DPoP during migration.
- `ProofTokenExpirationMode` (default `IssuedAt`): `IssuedAt` (client clock, no extra round trip), `Nonce` (server-issued nonce: server responds `401` with error `use_dpop_nonce` and a `DPoP-Nonce` response header; the client **retries** the request with a new proof containing that value in the `nonce` claim), or `Both`.
- `ProofTokenValidationParameters`: defaults to `dpop+jwt`, RS/PS/ES 256/384/512, no iss/aud/lifetime validation. Restrict `ValidAlgorithms` for FAPI.
- `EnableReplayDetection` (default `true`): `jti` cached for lifetime + skew.
- Other defaults: `ProofTokenLifetime` 5 s, `ProofTokenIssuedAtClockSkew` 25 s, `ProofTokenNonceClockSkew` 5 s, `ProofTokenMaxLength` 4000.

Nonces are Data Protection based: share Data Protection keys across API instances or nonces from one instance are rejected by another. The package name is `Duende.AspNetCore.Authentication.JwtBearer` (capital N).

### DPoP Validation Steps

The library validates the access token, the `DPoP` proof (JWT format, `cnf` match, HTTP method/URL, replay via cache, nonce, clock skew) and requires the `DPoP` authorization scheme.

## Private Key JWT Client Authentication (RFC 10070 Strict Audience, Assertion Lifetime)

`private_key_jwt` (`Client.ClientSecrets` of type `X509CertificateBase64` or `JsonWebKey`, plus `AddJwtBearerClientAuthentication()`) is the recommended FAPI 2.0 client authentication method. The client sends the signed JWT in the `client_assertion` body field with `client_assertion_type=urn:ietf:params:oauth:client-assertion-type:jwt-bearer`.

### Strict Audience Validation

[RFC 10070](https://www.rfc-editor.org/rfc/rfc10070.html) (successor of the RFC 7523bis draft) closes an audience-confusion gap: a client that trusts several authorization servers can be tricked by a malicious one into creating an assertion that another server accepts. Fix: bind each assertion to exactly one authorization server.

- `aud` = the server's **issuer identifier** as the only value (from the discovery `issuer`), **not** the token endpoint URL. The same applies to assertions sent to the PAR endpoint.
- Set the `typ` header to `client-authentication+jwt`.
- Only applies to client authentication. `jwt-bearer` *grants* may still use the issuer or token endpoint as audience.

```csharp
// IdentityServer v8
builder.Services.AddIdentityServer(opt =>
{
    opt.StrictClientAssertionAudienceValidation = true;   // default false
    // v7 (preview option): opt.Preview.StrictClientAssertionAudienceValidation = true; (string aud only)
});
```

Behavior in v8:

- **Off (default):** legacy audiences accepted (issuer, issuer + `/connect/token`, also PAR/CIBA endpoint URLs), `aud` arrays accepted. **But** if the assertion sets `typ: client-authentication+jwt`, strict validation is applied to that token.
- **On:** `aud` must be the issuer, as a string or a single-element array (multi-element arrays rejected), **and** the `typ` header must be `client-authentication+jwt` (RFC 10070 only *recommends* `typ`; strict mode *requires* it). A trailing-slash difference in the issuer is ignored in v8 strict mode, so don't rely on it.
- Update clients to send issuer audience + `typ` *before* enabling the option.
- FAPI 2.0 requires `aud` to be the issuer as a **string**; IdentityServer v8 strict mode also accepts a single-element array, so check that your clients send a string. Configuration alone does not make a deployment FAPI 2.0 compliant.

### Maximum Assertion Lifetime (v8.1+)

`IdentityServerOptions.MaxPrivateKeyJwtLifetime` (seconds, default `null` = no limit) rejects with `invalid_client` an assertion whose `exp` is more than that many seconds in the future (no clock skew added; `iat`/`nbf` not used). It also applies to API resource assertions at the introspection endpoint. `Client.MaxPrivateKeyJwtLifetime` overrides it per client (tighter *or* looser); API resources always use the global value. A value `<= 0` is invalid (global option throws when options are first resolved; client fails client validation). Custom `ISecretValidator`/`ISecretsListValidator` decorators must pass the `SecretValidationContext` through to the inner `ValidateAsync` overload, otherwise only the global limit applies.

## Pushed Authorization Requests (PAR)

**Availability:** PAR is available in current editions (Lite, Standard, Advanced, Custom; legacy Business/Enterprise) and requires IdentityServer **7.0 or later**. Only the legacy Starter edition lacks it.

PAR moves authorization parameters from the front channel (browser redirect URLs) to the back channel (direct HTTP POST), preventing parameter leakage and tampering.

### Why PAR

- Prevents exposure of authorization parameters (PII in scopes, claims)
- Prevents tampering with parameters (attacker changing scope)
- Keeps request URLs short (avoids browser/infrastructure URL length limits)
- Required by FAPI 2.0 Security Profile

### Server Configuration

```csharp
// Program.cs
builder.Services.AddIdentityServer(options =>
{
    // Require PAR globally
    options.PushedAuthorization.Required = false; // default

    // Lifetime of pushed authorization requests in seconds (default: 600 = 10 minutes)
    options.PushedAuthorization.Lifetime = 600; // seconds (int, not TimeSpan)

    // Allow redirect URIs not pre-registered (default: false)
    options.PushedAuthorization.AllowUnregisteredPushedRedirectUris = false;
});
```

### Per-Client Configuration

```csharp
new Client
{
    ClientId = "par_client",
    RequirePushedAuthorization = true,  // require PAR for this client
    PushedAuthorizationLifetime = 600   // 10 minutes, overrides global
}
```

### Client Usage (.NET 9+)

```csharp
// Program.cs
builder.Services
    .AddAuthentication(options =>
    {
        options.DefaultScheme = CookieAuthenticationDefaults.AuthenticationScheme;
        options.DefaultChallengeScheme = OpenIdConnectDefaults.AuthenticationScheme;
    })
    .AddCookie()
    .AddOpenIdConnect(OpenIdConnectDefaults.AuthenticationScheme, oidcOptions =>
    {
        // PushedAuthorizationBehavior.UseIfAvailable is the default in .NET 9+
        // To require PAR:
        oidcOptions.PushedAuthorizationBehavior = PushedAuthorizationBehavior.Require;
    });
```

**Availability:** PAR needs IdentityServer **>= 7.0** and the Lite, Standard, Advanced and Custom editions (legacy Business and Enterprise also; legacy Starter does not).

### Disabling PAR (legacy Starter Edition)

PAR requests are not processed in the legacy Starter edition. Disable the endpoint to reflect this in discovery:

```csharp
// Program.cs
builder.Services.AddIdentityServer(options =>
{
    options.Endpoints.EnablePushedAuthorizationEndpoint = false;
});
```

### PAR Configuration

Defaults: `PushedAuthorization.Required = false`, `PushedAuthorization.Lifetime = 600` (seconds, `int`), `AllowUnregisteredPushedRedirectUris = false`, `Client.RequirePushedAuthorization = false`, `Client.PushedAuthorizationLifetime = null` (per-client override), `Endpoints.EnablePushedAuthorizationEndpoint = true`. See [PAR](https://docs.duendesoftware.com/identityserver/tokens/par/).

## JWT Secured Authorization Requests (JAR)

JAR packages authorization request parameters in a signed JWT, making them tamperproof and enabling front-channel client authentication.

**How it works:** instead of sending plain query parameters (which a user or browser could alter), the client wraps all authorization request parameters (`scope`, `redirect_uri`, etc.) in a JWT signed with its private key and sends it as the `request` parameter. IdentityServer validates the signature against the public key registered on the client (`JsonWebKey` or `X509CertificateBase64` secret), so the parameters are **tamperproof** and the request is authenticated. Always state this when explaining JAR.

### Server Configuration

Configure the client to require signed request objects:

```csharp
var client = new Client
{
    ClientId = "foo",
    RequireRequestObject = true,

    ClientSecrets =
    {
        new Secret
        {
            // X509 cert base64-encoded
            Type = IdentityServerConstants.SecretTypes.X509CertificateBase64,
            Value = Convert.ToBase64String(cert.Export(X509ContentType.Cert))
        },
        new Secret
        {
            // RSA key as JWK
            Type = IdentityServerConstants.SecretTypes.JsonWebKey,
            Value = "{'e':'AQAB','kid':'...','kty':'RSA','n':'...'}"
        }
    }
};
```

The same key can be shared between client authentication (private_key_jwt) and signed authorize requests.

### Request JWTs by Reference

If using `request_uri`, IdentityServer fetches the JWT from the specified URL:

Request URI processing is **disabled by default** (`options.Endpoints.EnableJwtRequestUri = true` to enable) because anyone who knows a client ID can make IdentityServer fetch a URL of their choice before the user signs in: **Server-Side Request Forgery (SSRF)** (RFC 9101 §10.4). Error responses reveal whether hosts/ports exist on your network. **Prefer PAR**, where IdentityServer never fetches a caller-supplied URL.

If you enable it:

```csharp
// Program.cs
using idunno.Security;

idsvrBuilder.AddJwtRequestUriHttpClient(client =>
{
    client.Timeout = TimeSpan.FromSeconds(5);                 // default 10s
    client.MaxResponseContentBufferSize = 64 * 1024;          // request objects are small
})
    .ConfigurePrimaryHttpMessageHandler(() => SsrfSocketsHttpHandlerFactory.Create()); // idunno.Security.Ssrf
```

- Use a handler that validates the IP **when the connection opens** (e.g. `idunno.Security.Ssrf`: blocks loopback/private/link-local, https only, no redirects, no proxy). A `DelegatingHandler` that only checks the URL is **not** enough (`localhost` host names, redirects, DNS rebinding).
- **Do not add retries** to this HTTP client (the caller controls the URL) and exclude it from global retry policies such as Aspire service defaults.
- Keep `https`-only (RFC 9101 §5.2); restrict outgoing traffic from IdentityServer hosts; protect cloud metadata endpoints (e.g. IMDSv2 on AWS).

### Accessing Request Object Data

- In `ValidatedAuthorizeRequest`: use the `RequestObjectValues` dictionary
- In UI code: call `IIdentityServerInteractionService.GetAuthorizationContextAsync`, then access `RequestObjectValues` on the returned `AuthorizationRequest`

## FAPI 2.0 Compliance

**Version:** >= 7.3 (conformance report requires the corresponding license entitlement; see pricing page)

The FAPI 2.0 Security Profile is a set of OAuth security best practices for high-value scenarios (open banking, e-health, e-government).

### FAPI 2.0 Authorization Server Requirements Checklist

Key points (full list: [FAPI 2.0 specification](https://docs.duendesoftware.com/identityserver/tokens/fapi-2-0-specification/)):

- Discovery, no ROPC, no open redirectors: default behavior.
- Confidential clients only (`RequireClientSecret = true`); sender-constrained tokens (DPoP or mTLS); `private_key_jwt` or mTLS client authentication.
- Strict client assertion audience: `StrictClientAssertionAudienceValidation` (v8; `Preview.` in v7) plus `typ: client-authentication+jwt`.
- `RefreshTokenUsage = ReUse`; DPoP server nonce (`DPoPValidationMode`); `AuthorizationCodeLifetime = 60`; `JwtValidationClockSkew = TimeSpan.FromSeconds(10)`.
- PAR required (`RequirePushedAuthorization = true` on client or `PushedAuthorization.Required = true` globally); `RequirePkce = true`.

### FAPI 2.0 Server Setup

```csharp
builder.Services.AddIdentityServer(opt =>
{
    // Key management with PS256 support
    opt.KeyManagement.SigningAlgorithms.Add(
        new SigningAlgorithmOptions(SecurityAlgorithms.RsaSsaPssSha256));

    // DPoP signing algorithms
    opt.DPoP.SupportedDPoPSigningAlgorithms = [
        SecurityAlgorithms.RsaSsaPssSha256,
        SecurityAlgorithms.RsaSsaPssSha384,
        SecurityAlgorithms.RsaSsaPssSha512,
        SecurityAlgorithms.EcdsaSha256,
        SecurityAlgorithms.EcdsaSha384,
        SecurityAlgorithms.EcdsaSha512
    ];

    // Client assertion signing algorithms
    opt.SupportedClientAssertionSigningAlgorithms = [
        SecurityAlgorithms.RsaSsaPssSha256,
        SecurityAlgorithms.RsaSsaPssSha384,
        SecurityAlgorithms.RsaSsaPssSha512,
        SecurityAlgorithms.EcdsaSha256,
        SecurityAlgorithms.EcdsaSha384,
        SecurityAlgorithms.EcdsaSha512
    ];

    // Request object signing algorithms
    opt.SupportedRequestObjectSigningAlgorithms = [
        SecurityAlgorithms.RsaSsaPssSha256,
        SecurityAlgorithms.RsaSsaPssSha384,
        SecurityAlgorithms.RsaSsaPssSha512,
        SecurityAlgorithms.EcdsaSha256,
        SecurityAlgorithms.EcdsaSha384,
        SecurityAlgorithms.EcdsaSha512
    ];

    // FAPI 2.0 clock skew requirement
    opt.JwtValidationClockSkew = TimeSpan.FromSeconds(10);

    // Issuer as the only client assertion audience (RFC 10070)
    opt.StrictClientAssertionAudienceValidation = true;   // v7: opt.Preview.StrictClientAssertionAudienceValidation
});
```

### FAPI 2.0 Client Configuration

```csharp
new Client
{
    ClientId = "fapi_client",
    ClientSecrets = [
        new Secret
        {
            Type = IdentityServerConstants.SecretTypes.JsonWebKey,
            Value = "<JWT Key goes here>"
        }
    ],
    AllowedGrantTypes = GrantTypes.Code,
    RedirectUris = [
        "https://example.com/callback",
    ],
    AllowOfflineAccess = true,
    AllowedScopes = [ "openid", "profile", "api" ],
    RequireDPoP = true,                    // sender-constrained tokens
    RequirePushedAuthorization = true       // PAR required
}
```

### FAPI 2.0 API Configuration

```csharp
builder.Services.AddAuthentication()
    .AddJwtBearer(options =>
    {
        options.Authority = configuration.Authority;
        options.TokenValidationParameters.ValidateAudience = false;
        options.MapInboundClaims = false;
        options.TokenValidationParameters.ValidTypes = ["at+jwt"];
    });

builder.Services.ConfigureDPoPTokensForScheme(JwtBearerDefaults.AuthenticationScheme,
    dpopOptions =>
    {
        dpopOptions.ProofTokenValidationParameters.ValidAlgorithms =
        [
            SecurityAlgorithms.RsaSsaPssSha256,
            SecurityAlgorithms.RsaSsaPssSha384,
            SecurityAlgorithms.RsaSsaPssSha512,
            SecurityAlgorithms.EcdsaSha256,
            SecurityAlgorithms.EcdsaSha384,
            SecurityAlgorithms.EcdsaSha512
        ];
    });
```

### FAPI 2.0 HTTP Redirects

Starting in v8.0, IdentityServer unconditionally uses HTTP 303 (See Other) redirects from POST endpoints, in compliance with FAPI 2.0 Section 5.3.2.2.

### Private Key JWT vs mTLS for FAPI 2.0

Start with private key JWTs. mTLS is relatively challenging to maintain in production. Both are supported and FAPI 2.0 compliant.

## Post-Quantum Token Signing (ML-DSA)

IdentityServer 8.1 has **no built-in post-quantum signing**, but you can sign access tokens with ML-DSA (FIPS 204, JWT algorithms `ML-DSA-44/65/87` and JWK type `AKP` per RFC 9964) through extensibility points. Docs: https://docs.duendesoftware.com/identityserver/deployment/post-quantum-cryptography/ and the sample at https://docs.duendesoftware.com/identityserver/samples/tokens/#post-quantum-token-signing-ml-dsa

- **Start with post-quantum TLS** (TLS 1.3 + hybrid key exchange such as `X25519MLKEM768` on proxies/load balancers): "harvest now, decrypt later" is the urgent risk; token signatures are short-lived.
- Requirements: .NET 10+ `MLDsa` (experimental, `SYSLIB5006`), `Microsoft.IdentityModel.JsonWebTokens` 8.23+ (newer than what IdentityServer 8.1 references, so reference it in the host), Linux with OpenSSL 3.5+ or Windows CNG; macOS is unsupported. Check `MLDsa.IsSupported`.
- Gaps to fill: automatic key management only creates RSA (`RS*`/`PS*`) and ECDSA (`ES*`) keys, so load ML-DSA keys as **static signing credentials** and rotate manually; the JWKS endpoint skips unknown key types and the JWK model lacks `pub` (override `DiscoveryResponseGenerator.CreateJwkDocumentAsync` and replace `IHttpResponseWriter<JsonWebKeysResult>`); `at_hash`/`c_hash`/`s_hash` aren't defined for ML-DSA (draft spec, unsupported), so keep ID tokens on a classical algorithm via `Client.AllowedIdentityTokenSigningAlgorithms`.
- Configured signing credentials are preferred over automatic keys, so an ML-DSA credential becomes the default: restrict APIs that must stay classical with `ApiResource.AllowedAccessTokenSigningAlgorithms` (e.g. `RS256`), and ML-DSA APIs with `{ "ML-DSA-65" }`. One token can't serve APIs requiring different algorithms; request separate tokens (or use resource isolation).
- SAML: the default `ISamlSigningService` throws on a non-RSA/X.509 credential; register a custom one before adding ML-DSA. SAML has no PQC standard yet.
- Plan for size: an `ML-DSA-65` access token is ~4,800 chars (RS256 ~700): cookie (4 KB) and header (8 KB) limits, and raise `InputLengthRestrictions.IdTokenHint`/`LoginHintToken` (default 4000).
- Test relying parties against a JWKS containing an `AKP` key first; some libraries throw on unknown key types. Reference tokens or authorization-code-flow ID tokens over PQ TLS are alternatives.

## Edition Requirements Summary

| Feature                       | Lite | Standard | Advanced | Legacy editions                   |
| ----------------------------- | ---- | -------- | -------- | --------------------------------- |
| Static key management         | Yes  | Yes      | Yes      | All                               |
| Automatic key management      | No   | Add-on   | Yes      | Business, Enterprise              |
| PAR                           | Yes  | Yes      | Yes      | Business, Enterprise (not Starter)|
| DPoP                          | No   | Yes      | Yes      | Enterprise                        |
| Resource isolation (RFC 8707) | No   | Yes      | Yes      | Enterprise                        |
| FAPI 2.0 conformance report   | See pricing page (runtime-validated entitlement, v8.0+) | | | |
| mTLS client authentication    | Yes  | Yes      | Yes      | All                               |
| mTLS token binding            | Yes  | Yes      | Yes      | All                               |
| JAR (signed requests)         | No   | Yes      | Yes      | Enterprise                        |

Editions are Lite, Standard, Advanced and Custom (plus the free Community Edition); Starter/Business/Enterprise are legacy editions still honored for long-term customers. Check the [pricing page](https://duendesoftware.com/products/identityserver) for current plan details.

## Common Pitfalls

1. **Using `ClientCredentialStyle.AuthorizationHeader` with mTLS** - The default `AuthorizationHeader` style does not work in mTLS scenarios. Use `ClientCredentialStyle.PostBody` instead.

2. **Missing keyed HybridCache for DPoP** - DPoP replay detection (on by default) requires `AddKeyedHybridCache(ServiceProviderKeys.ProofTokenReplayHybridCache)`; add a distributed cache for multi-instance APIs. Without it, replay attacks are possible. Use Redis, SQL Server, or another durable cache in production.

3. **PAR lifetime too short** - The default 10 minutes balances security (FAPI 2.0 recommendation) with usability. If users take longer to authenticate (MFA, consent), increase the lifetime.

4. **DPoP key management** - The `DPoPJsonWebKey` must persist for the lifetime of tokens bound to it. Losing the key makes bound tokens unusable. Leaking it nullifies DPoP's security benefits.

5. **Confusing DPoP with client authentication** - DPoP proves token possession at the application layer. It is separate from client authentication (which proves client identity at the token endpoint). A client can use shared secrets for authentication and DPoP for token binding.

6. **Not enabling `AlwaysEmitConfirmationClaim` for mTLS without mTLS auth** - If you want certificate binding without certificate-based client authentication, you must set `MutualTls.AlwaysEmitConfirmationClaim = true`.

7. **Forgetting to configure DPoP proof validation algorithms** - For FAPI 2.0, explicitly set `ProofTokenValidationParameters.ValidAlgorithms` on the API side. Without this, the API may accept weaker algorithms.

8. **PAR not available in legacy Starter edition** - PAR requests are not processed in the legacy Starter edition (all current editions support it). Disable the endpoint via `options.Endpoints.EnablePushedAuthorizationEndpoint = false` so discovery accurately reflects this.

9. **Using the token endpoint URL as `aud` in client assertions** - RFC 10070 requires the issuer identifier as the only audience (and `typ: client-authentication+jwt`), for the PAR endpoint too. IdentityServer still accepts the legacy endpoint-URL audiences until strict validation applies (option enabled or `typ` header set), so move clients first, then enable `StrictClientAssertionAudienceValidation`.

10. **Assuming FIPS mode is an IdentityServer setting** - There is none. IdentityServer has no cryptographic implementations of its own; FIPS 140-3 posture comes from the OS cryptographic module (CNG/OpenSSL/Apple) and your configuration. RSA keys >= 2048 bits (`KeyManagement.RsaKeySize`), `RS*`/`PS*`/`ES*` are FIPS 186-5 approved algorithms. See https://docs.duendesoftware.com/identityserver/deployment/fips-compliance/.
