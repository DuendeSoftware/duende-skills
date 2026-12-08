# Fixing transport security behind the AWS ALB

## Why you get `IDX20803` / `http://` issuer
The ALB terminates TLS and forwards plain HTTP to Kestrel. Without the Forwarded Headers middleware, `Request.Scheme` is `http`, so IdentityServer builds the discovery document (issuer, jwks_uri, endpoints) with `http://`. Downstream APIs with `Authority = https://identity.example.com` then can't get the config or reject the issuer.

The fix:
1. Configure `ForwardedHeadersOptions` with `XForwardedFor | XForwardedProto`, **trust only your proxy 10.0.0.1** (`KnownProxies`), `ForwardLimit = 1`.
2. Call `app.UseForwardedHeaders()` **first** in the pipeline, so the request is seen as `https` before redirection, HSTS and IdentityServer run.
3. Add `UseHttpsRedirection()` (308) and strong HSTS (1 year, `includeSubDomains`, `preload`).
4. Pin `IssuerUri` from config as a safety net.

> Note: an AWS ALB usually has several, changing private IPs. If 10.0.0.1 isn't the only source address, use `KnownNetworks` with the VPC/subnet CIDR instead. Never clear KnownProxies/KnownNetworks to "accept all"; that lets anyone spoof `X-Forwarded-Proto`.

## Program.cs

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

// --- Reverse proxy: trust X-Forwarded-* only from the ALB ---
var proxyAddress = builder.Configuration["ReverseProxy:ProxyAddress"] ?? "10.0.0.1";
builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
    options.KnownProxies.Clear();
    options.KnownNetworks.Clear();          // remove loopback defaults, then add only our proxy
    options.KnownProxies.Add(IPAddress.Parse(proxyAddress));
    options.ForwardLimit = 1;
});

// --- HSTS: 1 year, subdomains, preload ---
builder.Services.AddHsts(options =>
{
    options.MaxAge = TimeSpan.FromDays(365);
    options.IncludeSubDomains = true;
    options.Preload = true;
});

// --- HTTPS redirection: permanent 308 to 443 ---
builder.Services.AddHttpsRedirection(options =>
{
    options.RedirectStatusCode = StatusCodes.Status308PermanentRedirect;
    options.HttpsPort = 443;
});

builder.Services.AddIdentityServer(options =>
    {
        // Belt and braces: issuer never depends on the inbound scheme/host
        options.IssuerUri = builder.Configuration["IdentityServer:IssuerUri"];
    })
    .AddDeveloperSigningCredential()
    // ... identity resources, API scopes and clients unchanged ...
    ;

builder.Services.AddRazorPages();

var app = builder.Build();

// 1. MUST be first: rewrites Scheme to https and RemoteIpAddress to the client IP
app.UseForwardedHeaders();

// 2. HSTS only outside development (avoid pinning localhost)
if (!app.Environment.IsDevelopment())
{
    app.UseHsts();
}

// 3. Redirect any real HTTP request to HTTPS
app.UseHttpsRedirection();

app.UseStaticFiles();
app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();

app.MapRazorPages();

app.Run();
```

(Keep the existing `AddInMemoryIdentityResources/ApiScopes/Clients` block as is; only the registration options and pipeline change.)

## Notes
- **Order matters:** `UseForwardedHeaders()` before `UseHsts`/`UseHttpsRedirection`/`UseIdentityServer`. Otherwise the redirect middleware sees `http` on every request from the ALB and loops, and IdentityServer still publishes `http://`.
- **Also set up the ALB:** an HTTP:80 listener that redirects to HTTPS:443, and TLS 1.2+ security policy (e.g. `ELBSecurityPolicy-TLS13-1-2-2021-06`). Kestrel's TLS settings don't apply because TLS ends at the ALB.
- **HSTS `preload`** commits the whole `example.com` subdomain tree to HTTPS for a long time. Only submit to the preload list once every subdomain serves HTTPS.
- **Check:** `curl https://identity.example.com/.well-known/openid-configuration` should show `"issuer":"https://identity.example.com"` and every endpoint as `https://`.
- Setting `IssuerUri` alone fixes the issuer but not the other endpoint URLs or redirect handling, so ForwardedHeaders is the real fix.
- Separately (not transport): this setup still has `AddDeveloperSigningCredential`, hardcoded secrets, implicit flow, `RequirePkce = false` and wildcard redirect URIs. Fix those before production.
