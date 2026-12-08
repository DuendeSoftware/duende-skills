# JAR `request_uri` (request objects by reference)

With `request_uri`, the client sends a URL; IdentityServer fetches the signed request object (JWT) from it.

## Risks
1. **SSRF** – the server makes outbound HTTP calls to attacker-chosen URLs: internal services, cloud metadata (`169.254.169.254`), localhost admin ports, port scanning.
2. **DoS / resource exhaustion** – slow or huge responses, many concurrent fetches tie up threads and connections.
3. **Content trust** – the fetched content is untrusted; it must be a signed JWT verified against the client's keys.
4. **Information leakage / tracking** of users via fetches to partner hosts; also timing oracles.
5. **Caching / replay** of request objects if `jti`/`exp` aren't enforced.
6. Confusion with PAR's `urn:ietf:params:oauth:request_uri:` values.

## Safer alternative
Prefer **PAR**: the client pushes the request object to `/connect/par` and gets a `request_uri` (URN) that IdentityServer resolves internally — no outbound fetch. If partners can use PAR, leave external `request_uri` disabled.

## Configuring it safely
```csharp
builder.Services.AddIdentityServer(options =>
{
    options.Endpoints.EnableJwtRequestUri = true;   // off by default

    // Only accept strong signatures on request objects
    options.SupportedRequestObjectSigningAlgorithms = ["PS256", "ES256"];
})
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

// Harden the HttpClient used to fetch request objects
builder.Services.AddHttpClient(IdentityServerConstants.HttpClients.JwtRequestUriHttpClient, c =>
{
    c.Timeout = TimeSpan.FromSeconds(5);
    c.MaxResponseContentBufferSize = 64 * 1024;
})
.ConfigurePrimaryHttpMessageHandler(() => new SocketsHttpHandler
{
    AllowAutoRedirect = false,
    ConnectCallback = SafeConnect   // block private/loopback/link-local IPs
});
```

A safe connect callback resolves DNS and refuses private ranges (10/8, 172.16/12, 192.168/16, 127/8, 169.254/16, ::1, fc00::/7), preventing DNS-rebinding tricks.

Optionally replace `IJwtRequestUriHttpClient` with your own implementation that only fetches from an allowlist of partner host names per client:

```csharp
public class AllowlistJwtRequestUriHttpClient(IHttpClientFactory f, IClientStore clients) : IJwtRequestUriHttpClient
{
    public async Task<string?> GetJwtAsync(string url, Client client)
    {
        var uri = new Uri(url);
        var allowed = client.Properties.TryGetValue("request_uri_hosts", out var hosts)
            ? hosts.Split(',') : [];
        if (uri.Scheme != "https" || !allowed.Contains(uri.Host, StringComparer.OrdinalIgnoreCase))
            return null;
        var http = f.CreateClient(IdentityServerConstants.HttpClients.JwtRequestUriHttpClient);
        var res = await http.GetAsync(uri);
        if (!res.IsSuccessStatusCode) return null;
        if (res.Content.Headers.ContentType?.MediaType != "application/oauth-authz-req+jwt") return null;
        return await res.Content.ReadAsStringAsync();
    }
}
builder.Services.AddTransient<IJwtRequestUriHttpClient, AllowlistJwtRequestUriHttpClient>();
```

## Client settings
```csharp
new Client
{
    ClientId = "partner_app",
    AllowedGrantTypes = GrantTypes.Code,
    RequirePkce = true,
    RequireRequestObject = true,
    ClientSecrets = { new Secret { Type = IdentityServerConstants.SecretTypes.JsonWebKey, Value = partnerPublicJwk } },
    RedirectUris = { "https://partner.example.com/cb" },
    AllowedScopes = { "openid", "api1" },
    Properties = { ["request_uri_hosts"] = "requests.partner.example.com" }
}
```

## Checklist
- HTTPS only, no redirects, short timeout, size cap.
- Block internal network ranges; ideally egress via a proxy with allowlist.
- Require signed request objects (`RequireRequestObject`), check `iss`, `aud`, `exp`, `typ=oauth-authz-req+jwt`.
- Rate-limit the authorize endpoint; log and monitor fetches.
- Enable it only for partners who need it; recommend PAR instead.
