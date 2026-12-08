# The issuer when moving from IIS on Windows to Kestrel behind nginx

## The risk
The issuer (`iss` in tokens, `issuer` in discovery) **must stay exactly the same**: scheme, host, port, path, case and trailing slash. Your IS4 app doesn't set `IssuerUri`, so the issuer is **derived from each incoming request**. Under IIS that was the public URL, for example `https://identity.example.com`. Behind nginx, without extra configuration, Kestrel sees `http://localhost:5000` or `http://127.0.0.1:5000`. That gives you:
- `issuer: "http://localhost:5000"` and http endpoint URLs in discovery
- All existing tokens rejected by APIs (issuer mismatch), OIDC clients failing discovery and id_token validation, and mixed-content redirects

Other things that can change it:
- An IIS **virtual directory / PathBase** (`https://host/identity`) that nginx doesn't reproduce
- Host header **case**, or a non-default port
- A trailing slash

## What to do
1. **Record the current value** from production: `GET https://<current>/.well-known/openid-configuration` and copy `issuer` exactly.
2. **Set it explicitly** in Duende so it no longer depends on the proxy:
```csharp
builder.Services.AddIdentityServer(options =>
{
    options.IssuerUri = "https://identity.example.com"; // exact old value
    options.LicenseKey = builder.Configuration["IdentityServer:LicenseKey"];
});
```
3. **Still configure forwarded headers.** `IssuerUri` only fixes `iss`. The endpoint URLs in discovery, redirects, cookie `Secure` flags and HTTPS detection still come from the request:
```csharp
using Microsoft.AspNetCore.HttpOverrides;

builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedFor
                       | ForwardedHeaders.XForwardedProto
                       | ForwardedHeaders.XForwardedHost;
    o.KnownProxies.Add(IPAddress.Parse("10.0.0.5")); // your nginx (or clear lists if fully trusted network)
});

var app = builder.Build();
app.UseForwardedHeaders();   // before UseIdentityServer and everything else
// app.UsePathBase("/identity"); // only if the IIS app was in a virtual directory
app.UseRouting();
app.UseIdentityServer();
```
   nginx:
```nginx
location / {
    proxy_pass         http://127.0.0.1:5000;
    proxy_set_header   Host              $host;
    proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
    proxy_set_header   X-Forwarded-Proto $scheme;
    proxy_set_header   X-Forwarded-Host  $host;
    proxy_buffer_size  128k;   # large auth cookies/headers
    proxy_buffers      4 256k;
}
```
4. **Verify after the cutover.** In discovery, check that `issuer` matches the old value exactly and that every endpoint is `https://` on the public host. Also check that a token issued *before* the migration still validates at your APIs.

## Other things that change in the same move
- **Data Protection:** the content root changes from `C:\inetpub\...` to `/app`, and that's the default application discriminator. Set `SetApplicationName("<old value>")` and move the key ring. Under IIS it may have been in the registry or the user profile, so copy it to a persistent store such as the DB or a shared volume. Otherwise persisted grants, cookies and managed signing keys can't be decrypted.
- **Signing keys:** if you used `AddDeveloperSigningCredential`, carry `tempkey.jwk` over (or use `AddValidationKey`), or use automatic key management. Any certificate that came from the Windows certificate store now has to be loaded from a file or Key Vault.
- **Multiple Linux instances** need a shared Data Protection key ring and operational store.
