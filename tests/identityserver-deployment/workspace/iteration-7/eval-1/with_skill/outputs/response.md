# Fixing http:// URLs in discovery behind Nginx

## Cause
Nginx terminates TLS and talks plain HTTP to Kestrel. IdentityServer works out its issuer and endpoint URLs from the incoming request's scheme and host. So it sees `http`, and discovery publishes `http://` URLs. That also breaks cookies: they lose the `Secure` attribute, so browsers reject `SameSite=None` cookies.

## Fix: the ForwardedHeaders middleware, placed before IdentityServer

### Option 1: environment variable (simplest)
```
ASPNETCORE_FORWARDEDHEADERS_ENABLED=true
```
This adds the middleware for you and trusts forwarded headers from a single proxy.

### Option 2: explicit configuration in Program.cs (more control)
```csharp
using System.Net;
using Duende.IdentityServer;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor |
                               ForwardedHeaders.XForwardedProto |
                               ForwardedHeaders.XForwardedHost;

    // The Nginx proxy's IP address. By default only localhost is trusted.
    options.KnownProxies.Add(IPAddress.Parse("10.0.0.10"));
    // or a network range:
    // options.KnownNetworks.Add(new IPNetwork(IPAddress.Parse("10.0.0.0"), 24));

    options.ForwardLimit = 1; // one proxy in front of the app
});

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();

// Must run FIRST: before IdentityServer and authentication
app.UseForwardedHeaders();

app.UseIdentityServer();

app.MapGet("/", () => "IdentityServer is running");

app.Run();
// ... Config class unchanged
```

### Nginx must send the headers
```nginx
location / {
    proxy_pass         http://identityserver:5000;
    proxy_set_header   Host              $host;
    proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
    proxy_set_header   X-Forwarded-Proto $scheme;
    proxy_set_header   X-Forwarded-Host  $host;
}
```

## Notes
- Leave `KnownProxies`/`KnownNetworks` at their defaults only if Nginx runs on the same machine (localhost). Otherwise .NET silently ignores the headers.
- Avoid clearing KnownProxies/KnownNetworks to trust everyone. A client could then spoof the headers.
- **To verify:** open `https://your-host/.well-known/openid-configuration` and check that `issuer` and every endpoint start with `https://`.
- Hardcoding `IssuerUri` only fixes the issuer value. The endpoint URLs and cookies still need forwarded headers, so fix the proxy setup instead.
