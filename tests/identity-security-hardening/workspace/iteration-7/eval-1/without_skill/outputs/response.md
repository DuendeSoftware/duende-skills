# Fixing transport security behind the AWS ALB

## Why it breaks

The ALB ends TLS and sends plain HTTP to Kestrel. Without forwarded headers, ASP.NET Core thinks the request scheme is `http`. IdentityServer then builds the issuer and every discovery URL as `http://...`. Downstream APIs expect `https://identity.example.com`, so they fail with IDX20803 or an issuer mismatch.

## The fix

1. Use `ForwardedHeadersMiddleware` to process `X-Forwarded-For`, `X-Forwarded-Proto` and `X-Forwarded-Host`. Only trust the proxy at `10.0.0.1`. Run it **first** in the pipeline.
2. Optionally pin `IssuerUri` from configuration, so the issuer stays stable whatever the request host is.
3. Add HSTS (2 years, includeSubDomains, preload) and HTTPS redirection.

```csharp
using System.Net;
using Duende.IdentityServer;
using Duende.IdentityServer.Models;
using Microsoft.AspNetCore.HttpOverrides;
using Serilog;

var builder = WebApplication.CreateBuilder(args);

builder.Host.UseSerilog((ctx, lc) => lc
    .WriteTo.Console()
    .ReadFrom.Configuration(ctx.Configuration));

// --- Reverse proxy / forwarded headers ---
builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor
                             | ForwardedHeaders.XForwardedProto
                             | ForwardedHeaders.XForwardedHost;

    // Trust ONLY our ALB. Clear the defaults (loopback only) and add the proxy.
    options.KnownProxies.Clear();
    options.KnownNetworks.Clear(); // in .NET 10: options.KnownIPNetworks.Clear()
    var proxy = builder.Configuration["ReverseProxy:ProxyAddress"] ?? "10.0.0.1";
    options.KnownProxies.Add(IPAddress.Parse(proxy));

    options.ForwardLimit = 1;
    // Restrict X-Forwarded-Host to our public host(s)
    options.AllowedHosts = new List<string> { "identity.example.com" };
});

// --- HSTS ---
builder.Services.AddHsts(options =>
{
    options.MaxAge = TimeSpan.FromDays(730);
    options.IncludeSubDomains = true;
    options.Preload = true;
});

builder.Services.AddHttpsRedirection(options =>
{
    options.RedirectStatusCode = StatusCodes.Status308PermanentRedirect;
    options.HttpsPort = 443;
});

builder.Services.AddIdentityServer(options =>
    {
        // Pin the issuer so it never depends on the incoming request
        options.IssuerUri = builder.Configuration["IdentityServer:IssuerUri"];
    })
    .AddDeveloperSigningCredential()
    // ... resources, scopes, clients unchanged ...
    ;

builder.Services.AddRazorPages();

var app = builder.Build();

// MUST be first so scheme/host/remote IP are correct for everything that follows
app.UseForwardedHeaders();

if (!app.Environment.IsDevelopment())
{
    app.UseHsts();
}
app.UseHttpsRedirection();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();

app.MapRazorPages();

app.Run();
```

`appsettings.json` already has `IdentityServer:IssuerUri` and `ReverseProxy:ProxyAddress`. Also tighten `"AllowedHosts": "identity.example.com"`.

## Notes

- **Order matters.** `UseForwardedHeaders` must run before HSTS, HTTPS redirection and `UseIdentityServer`. If it runs later, the redirect sees `http` and loops forever.
- **Health checks.** If the ALB health check hits the target over HTTP without `X-Forwarded-Proto`, HTTPS redirection returns 308. Exclude the health endpoint, or point the check at a path that tolerates redirects.
- **Proxy address.** If the ALB has several or changing private IPs (ALBs do), trust the subnet instead: `options.KnownNetworks.Add(new IPNetwork(IPAddress.Parse("10.0.0.0"), 24))`. Use `KnownIPNetworks` on .NET 10.
- **Pinning `IssuerUri`.** This hides scheme problems in the issuer, but endpoint URLs in discovery still use the request scheme. You still need forwarded headers.
- **Verify.** `curl https://identity.example.com/.well-known/openid-configuration`: every URL must start with `https://`.
- **Preload.** Only set `Preload = true` once every subdomain serves HTTPS. Then submit the domain to hstspreload.org.
- **Developer signing key.** `AddDeveloperSigningCredential` is still there. Replace it for production. That is out of scope here, but it matters.
