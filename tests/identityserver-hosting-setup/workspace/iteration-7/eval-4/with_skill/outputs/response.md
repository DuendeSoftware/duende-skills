# Fixing http:// URLs and non-secure cookies behind nginx

nginx terminates TLS and forwards plain HTTP, so ASP.NET Core thinks the request scheme is `http`. IdentityServer infers its issuer/discovery URLs from the request, and cookies get no `Secure` flag. Fix it with the Forwarded Headers middleware.

## nginx
```nginx
location / {
    proxy_pass         http://localhost:5000;
    proxy_set_header   Host $host;
    proxy_set_header   X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header   X-Forwarded-Proto $scheme;
    proxy_set_header   X-Forwarded-Host $host;
}
```

## Program.cs
```csharp
using System.Net;
using Microsoft.AspNetCore.HttpOverrides;

var builder = WebApplication.CreateBuilder(args);

builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor |
                               ForwardedHeaders.XForwardedHost |
                               ForwardedHeaders.XForwardedProto;
    // Only trust your proxy
    options.KnownProxies.Add(IPAddress.Parse("10.0.0.5")); // nginx IP
    options.ForwardLimit = 1;
});

builder.Services.AddIdentityServer()
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();

app.UseForwardedHeaders();   // FIRST – before anything that reads scheme/host
app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();

app.MapGet("/", () => "Hello World!");
app.Run();
```

Simple alternative (containers/K8s): set env var `ASPNETCORE_FORWARDEDHEADERS_ENABLED=true` (forwards For + Proto, trusts all proxies — only safe if the app isn't reachable directly).

Notes:
- If nginx is on the same host, loopback is trusted by default; otherwise add `KnownProxies`/`KnownNetworks` or the headers are ignored silently.
- Don't "fix" this by hard-coding `IssuerUri` – that masks the problem and cookies would still be insecure.
- Verify: `/.well-known/openid-configuration` shows `https://`, and cookies have `Secure`.
