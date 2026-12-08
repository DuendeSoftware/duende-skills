# Two proxies (Cloudflare → Nginx → IdentityServer): wrong host in discovery

## The issue
The ForwardedHeaders middleware's defaults are built for **one** proxy, and it only trusts **localhost**:
- `ForwardLimit = 1`: it processes only the last entry in `X-Forwarded-*`, which is the value Nginx added, not Cloudflare's original value.
- `KnownProxies`/`KnownNetworks` default to `127.0.0.1/8` and `::1`. If Nginx isn't on localhost, the headers are **ignored completely**. And for a chain, every hop must be trusted before the middleware walks back further.
- `ASPNETCORE_FORWARDEDHEADERS_ENABLED=true` only covers the single-proxy case.
- Also, `XForwardedHost` isn't enabled unless you add it. Nginx may also overwrite `X-Forwarded-Host` instead of passing Cloudflare's value through.

The result is that IdentityServer derives the issuer from Nginx's internal host or scheme, so discovery shows the wrong host.

## Fix
```csharp
using System.Net;
using Microsoft.AspNetCore.HttpOverrides;

builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor |
                               ForwardedHeaders.XForwardedProto |
                               ForwardedHeaders.XForwardedHost;

    // Two proxies in the chain
    options.ForwardLimit = 2;

    // Trust Nginx
    options.KnownProxies.Add(IPAddress.Parse("10.0.0.5"));

    // Trust Cloudflare's published ranges (https://www.cloudflare.com/ips/), e.g.:
    options.KnownNetworks.Add(new IPNetwork(IPAddress.Parse("173.245.48.0"), 20));
    options.KnownNetworks.Add(new IPNetwork(IPAddress.Parse("103.21.244.0"), 22));
    // ... add all Cloudflare IPv4/IPv6 ranges (keep the list updated)

    // Restrict accepted hosts so a spoofed X-Forwarded-Host can't change the issuer
    options.AllowedHosts = new[] { "login.example.com" };
});

var app = builder.Build();

app.UseForwardedHeaders();   // first, before UseIdentityServer/authentication
app.UseIdentityServer();
```

## Nginx: append, don't overwrite
```nginx
proxy_set_header X-Forwarded-For   $proxy_add_x_forwarded_for;   # appends Cloudflare's client IP chain
proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;      # keep https from Cloudflare
proxy_set_header X-Forwarded-Host  $host;                        # the public host Cloudflare sent
proxy_set_header Host              $host;
```
Use `$scheme` for X-Forwarded-Proto only if Nginx itself receives HTTPS from Cloudflare (Full/Strict SSL mode). Otherwise it reports `http`.

## Verify
- Check `/.well-known/openid-configuration`. `issuer` and the endpoints should be `https://login.example.com/...`.
- Log `HttpContext.Request.Scheme`, `Host` and `Connection.RemoteIpAddress` in a temporary diagnostic endpoint.
- Use the same public host on every instance, so the issuer is consistent. With a single issuer you could also pin it with `IdentityServerOptions.IssuerUri`, but fix the headers anyway, because redirects and cookie `Secure` flags depend on them.
