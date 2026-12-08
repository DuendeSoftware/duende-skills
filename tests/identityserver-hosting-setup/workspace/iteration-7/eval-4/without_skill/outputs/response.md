# IdentityServer behind nginx

nginx terminates TLS and forwards plain HTTP, so Kestrel thinks the request scheme is `http`. IdentityServer builds discovery URLs from the request, and cookies get `Secure` only when the request is HTTPS. Fix: forward the headers and use the Forwarded Headers middleware.

**nginx:**
```nginx
location / {
    proxy_pass         http://localhost:5000;
    proxy_set_header   Host $host;
    proxy_set_header   X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header   X-Forwarded-Proto $scheme;
    proxy_set_header   X-Forwarded-Host $host;
}
```

**Program.cs:**
```csharp
using Microsoft.AspNetCore.HttpOverrides;
using System.Net;

var builder = WebApplication.CreateBuilder(args);

builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor
                             | ForwardedHeaders.XForwardedProto
                             | ForwardedHeaders.XForwardedHost;
    // Trust only your proxy
    options.KnownProxies.Add(IPAddress.Parse("10.0.0.10"));
    // or options.KnownIPNetworks.Add(new System.Net.IPNetwork(IPAddress.Parse("10.0.0.0"), 8));
});

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();

app.UseForwardedHeaders();   // FIRST, before anything that reads scheme/host
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!");
app.Run();
```

Notes:
- By default only loopback proxies are trusted; if nginx is on another host/container, add it to `KnownProxies`/`KnownIPNetworks` or the headers are ignored (don't clear them blindly in production).
- Alternatively set `ASPNETCORE_FORWARDEDHEADERS_ENABLED=true`.
- Optionally set `options.IssuerUri` explicitly for a stable issuer, but forwarded headers are still needed for correct endpoint URLs and secure cookies.
- Verify with `/.well-known/openid-configuration`.
