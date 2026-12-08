# JAR `request_uri` (request objects by reference): risks and safe configuration

## The risk: Server-Side Request Forgery (SSRF)

With `request_uri`, the authorize request says "fetch my request object from this URL", and **IdentityServer makes an outgoing HTTP request to a URL chosen by the caller**:

- It happens **before the user signs in**. Anyone who knows a client ID (they're public) can trigger it (RFC 9101 §10.4).
- An attacker can point it at internal hosts (`http://10.0.0.5:6379`, `http://localhost:8080/admin`) or cloud metadata (`http://169.254.169.254/...`) to reach services inside your network.
- **Error responses and timing** show whether internal hosts and ports exist (network scanning).
- Simple URL allowlists can be bypassed with redirects, `localhost`-style host names, alternate IP encodings and **DNS rebinding** (the name resolves to a public IP at check time and a private one at connect time).
- It can also be abused for resource exhaustion (slow or huge responses) and amplification.

That's why request URI processing is **disabled by default** in IdentityServer.

## Recommendation: use PAR instead

**Pushed Authorization Requests** cover the same need (large or confidential parameters, sent by reference) without the SSRF risk. The partner POSTs the signed request object to `/connect/par` (authenticated, back channel), gets back `request_uri=urn:ietf:params:oauth:request_uri:...`, and IdentityServer **never fetches any URL**. PAR is FAPI 2.0's model and is available in Lite and up (IdentityServer ≥ 7.0).

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.Endpoints.EnableJwtRequestUri = false;        // default: keep off
    options.PushedAuthorization.Required = false;          // or require it for partners per client
});

new Client
{
    ClientId = "partner_a",
    RequireRequestObject = true,          // signed JAR
    RequirePushedAuthorization = true,    // pass it by reference via PAR
    ClientSecrets = { new Secret { Type = IdentityServerConstants.SecretTypes.JsonWebKey, Value = partnerPublicJwk } },
    // ...
};
```

## If you must enable `request_uri`

```csharp
using idunno.Security;   // NuGet: idunno.Security.Ssrf

var idsvr = builder.Services.AddIdentityServer(options =>
    {
        options.Endpoints.EnableJwtRequestUri = true;
    })
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients)
    .AddJwtBearerClientAuthentication();

idsvr.AddJwtRequestUriHttpClient(client =>
    {
        client.Timeout = TimeSpan.FromSeconds(5);         // default 10s
        client.MaxResponseContentBufferSize = 64 * 1024;  // request objects are small
    })
    // Validates the resolved IP when the connection opens: blocks loopback/private/link-local,
    // https only, no redirects, no proxy, so it also covers DNS rebinding
    .ConfigurePrimaryHttpMessageHandler(() => SsrfSocketsHttpHandlerFactory.Create());
```

Hardening checklist:
1. **Connect-time IP validation** (as above). A `DelegatingHandler` that only inspects the URL string is **not enough** (host names that resolve to localhost, redirects, DNS rebinding).
2. **No retries** on this HttpClient: the attacker controls the URL. Exclude it from global resilience or retry policies (for example the Aspire service defaults `AddStandardResilienceHandler`).
3. **HTTPS only** (RFC 9101 §5.2), no redirects, short timeout, small response size limit.
4. **Network egress controls**: firewall the IdentityServer hosts so they can only reach the partners' public endpoints. Protect cloud metadata (IMDSv2 on AWS, no hop-limit bypass).
5. Optionally allowlist each partner's request_uri hosts. A custom `IJwtRequestUriHttpClient` can check that the host belongs to the requesting client.
6. Still require **signed** request objects (`RequireRequestObject = true`) with registered partner keys (`JsonWebKey` / `X509CertificateBase64`), so a fetched object can't be forged, and restrict `SupportedRequestObjectSigningAlgorithms` (e.g. PS256/ES256).
7. Monitor and rate-limit authorize requests that use `request_uri`.

Note: JAR requires the Standard or Advanced edition (legacy Enterprise).
