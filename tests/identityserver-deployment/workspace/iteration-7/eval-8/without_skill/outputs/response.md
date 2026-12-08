# Forwarded headers with Cloudflare → Nginx → IdentityServer

## The issue
`ForwardedHeadersOptions.ForwardLimit` defaults to **1**, and `KnownProxies`/`KnownNetworks` default to **loopback only**. With two proxies:
- `X-Forwarded-For` becomes `client, cloudflare-ip`, and the middleware processes only the last entry from the right.
- The middleware only applies headers when the immediate sender (Nginx) is a known proxy; if Nginx isn't in `KnownProxies`, nothing is applied at all.
- Also, Nginx often overwrites `X-Forwarded-Host`/`Host` with its own upstream name (e.g. `proxy_set_header Host $proxy_host` default) or doesn't pass Cloudflare's headers through, so the host IdentityServer sees is the internal one.

## Fix
```csharp
using Microsoft.AspNetCore.HttpOverrides;
using System.Net;

builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor
                             | ForwardedHeaders.XForwardedProto
                             | ForwardedHeaders.XForwardedHost;

    options.ForwardLimit = 2;  // two proxies in the chain

    // Nginx
    options.KnownProxies.Add(IPAddress.Parse("10.0.0.5"));
    // Cloudflare ranges (https://www.cloudflare.com/ips/) – keep up to date
    foreach (var cidr in new[] { "173.245.48.0/20", "103.21.244.0/22", "103.22.200.0/22",
        "103.31.4.0/22", "141.101.64.0/18", "108.162.192.0/18", "190.93.240.0/20",
        "188.114.96.0/20", "197.234.240.0/22", "198.41.128.0/17", "162.158.0.0/15",
        "104.16.0.0/13", "104.24.0.0/14", "172.64.0.0/13", "131.0.72.0/22" })
    {
        options.KnownIPNetworks.Add(System.Net.IPNetwork.Parse(cidr));
    }

    options.AllowedHosts = new[] { "login.example.com" }; // reject spoofed hosts
});

var app = builder.Build();
app.UseForwardedHeaders();     // before UseIdentityServer
app.UseIdentityServer();
```
(On .NET < 10 use `KnownNetworks.Add(new IPNetwork(...))`.)

Nginx must append rather than replace and pass the original host:
```nginx
proxy_set_header Host              $host;
proxy_set_header X-Forwarded-For   $proxy_add_x_forwarded_for;
proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;   # from Cloudflare (or https)
proxy_set_header X-Forwarded-Host  $host;
```
Note if each proxy sends a single value for Proto/Host, the counts across headers must line up, or the middleware stops processing; simplest is to have Nginx forward the original values once.

Alternative if the host is fixed: set `options.IssuerUri = "https://login.example.com"` in IdentityServer — but endpoint URLs still come from the request, so fixing forwarded headers is the real solution.

Debug tip: temporarily log `ctx.Request.Scheme`, `Host`, `Connection.RemoteIpAddress` and the raw `X-Forwarded-*` headers after `UseForwardedHeaders` to see what's applied.
