# Fixing http:// URLs in discovery behind Nginx

Nginx terminates TLS and forwards plain HTTP to Kestrel, so ASP.NET Core sees `Request.Scheme == "http"`. IdentityServer builds discovery URLs from the request, so you get `http://`. Fix it with the Forwarded Headers middleware, placed **before** `UseIdentityServer()`.

```csharp
using Duende.IdentityServer;
using Microsoft.AspNetCore.HttpOverrides;
using System.Net;

var builder = WebApplication.CreateBuilder(args);

builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor
                             | ForwardedHeaders.XForwardedProto
                             | ForwardedHeaders.XForwardedHost;

    // Only trust your proxy. Defaults are loopback only, so a proxy on another
    // host/container is ignored unless you add it here.
    options.KnownProxies.Add(IPAddress.Parse("10.0.0.10"));
    // or: options.KnownIPNetworks.Add(new System.Net.IPNetwork(IPAddress.Parse("10.0.0.0"), 8));
});

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();

app.UseForwardedHeaders();   // must be first
app.UseIdentityServer();

app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

Nginx must send the headers:

```nginx
location / {
    proxy_pass         http://identityserver:8080;
    proxy_set_header   Host              $host;
    proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
    proxy_set_header   X-Forwarded-Proto $scheme;
    proxy_set_header   X-Forwarded-Host  $host;
}
```

Notes:
- Don't clear `KnownProxies`/`KnownNetworks` to trust everyone unless the app is unreachable except through the proxy — otherwise clients can spoof headers.
- Alternative: set `ASPNETCORE_FORWARDEDHEADERS_ENABLED=true` (but that clears known proxies, trusting all).
- As a last resort you can pin `options.IssuerUri = "https://login.example.com"`, but that only fixes the issuer, not the endpoint URLs; forwarded headers is the proper fix.
