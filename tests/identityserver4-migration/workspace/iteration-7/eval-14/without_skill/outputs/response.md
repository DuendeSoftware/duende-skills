# Issuer when moving from IIS to Kestrel behind nginx

Without `IssuerUri`, IdentityServer derives the issuer from the incoming request: scheme + host (+ port) + PathBase. Tokens contain `iss` with that value, and clients/APIs validate it (`Authority`/`ValidIssuer`). If the derived value changes, **every client and API rejects tokens** and discovery/JWKS URLs point to wrong places.

## Risks with nginx
- **Scheme**: nginx terminates TLS and forwards HTTP to Kestrel → issuer becomes `http://...` instead of `https://...`.
- **Host/port**: Kestrel sees `localhost:5000` (or upstream name) instead of `login.example.com`, unless `Host` is passed through.
- **Path base**: under IIS you may have been hosted in a virtual directory (`/identity`) → `PathBase` set by IIS. Behind nginx, a location `/identity/` won't set PathBase automatically.
- **Case**: IIS host names may have been mixed-case; issuer comparison is case-sensitive in some client libraries. Duende lowercases the issuer by default (`LowerCaseIssuerUri = true`), same as IS4.
- Trailing slash differences.

## What to do
1. Record the current issuer from production: `GET https://.../.well-known/openid-configuration` → `issuer`.
2. Configure forwarded headers in the app (first middleware):
```csharp
builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto | ForwardedHeaders.XForwardedHost;
    o.KnownProxies.Add(IPAddress.Parse("10.0.0.10")); // your nginx
});
...
app.UseForwardedHeaders();
// if hosted under a sub path:
app.UsePathBase("/identity");
app.UseRouting();
app.UseIdentityServer();
```
   Note: on Linux, `ASPNETCORE_FORWARDEDHEADERS_ENABLED=true` also works but trusts any proxy.
3. nginx:
```nginx
location / {
    proxy_pass         http://127.0.0.1:5000;
    proxy_set_header   Host $host;
    proxy_set_header   X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header   X-Forwarded-Proto $scheme;
    proxy_set_header   X-Forwarded-Host $host;
}
```
4. **Strongly consider pinning the issuer** so it can't drift:
```csharp
builder.Services.AddIdentityServer(options =>
{
    options.IssuerUri = "https://login.example.com"; // exactly the old value
});
```
   This fixes `iss` only; endpoint URLs in discovery still come from the request, so forwarded headers are still needed.
5. Verify after deployment that discovery `issuer`, `jwks_uri`, and endpoint URLs are identical to before (https, right host, right path).
6. Other related items: same signing keys (or validation key) and shared Data Protection key ring across instances — otherwise tokens/cookies still break even with a correct issuer. Cookie `Secure`/SameSite depends on correct scheme detection too. Increase nginx `proxy_buffer_size` if large headers/cookies cause 502s.
