# Why every space shows the same issuer

Spaces get their issuer by **inferring it from the request**: the public origin plus the path base, which the space middleware sets. Without anything overriding it, each space gets its own `iss`:

- `https://acme.example.com`
- `https://login.example.com/t/contoso`

`options.IssuerUri = "https://login.example.com"` replaces that inference with one fixed value. Every space then returns the same `issuer` in discovery and the same `iss` in tokens. Each space's data and endpoints are still separate, but relying parties can no longer tell the spaces apart by issuer, so it defeats the purpose of having one issuer per space.

Current versions refuse to start when Spaces is registered and `IssuerUri` is set, unless you set `SpacesOptions.AllowSharedIssuerUri = true`. If your app starts anyway, you are probably on an older build or have opted in with that flag. Remove it.

## Fix

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.EmitStaticAudienceClaim = true;
    // options.IssuerUri = "https://login.example.com";   // REMOVE
})
    .AddStorage(s => s.AddSqlite(o => o.ConnectionString = cs))
    .AddConfigurationStorage()
    .AddOperationalStorage()
    .AddSpaces(o =>
    {
        // AllowSharedIssuerUri = false (default). Don't enable it.
    });

builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    o.ForwardedHeaders = ForwardedHeaders.XForwardedHost | ForwardedHeaders.XForwardedProto;
    o.KnownProxies.Add(IPAddress.Parse("10.0.0.5"));
});

app.UseForwardedHeaders();   // the inferred issuer needs the public host and scheme
app.UseSpaceResolution();    // sets PathBase (/t/acme) before IdentityServer runs
app.UseRouting();
app.UseIdentityServer();
```

## Check

1. Open `https://login.example.com/t/acme/.well-known/openid-configuration`. It should return `"issuer": "https://login.example.com/t/acme"`.
2. The reverse proxy must forward `X-Forwarded-Host` and `X-Forwarded-Proto`, and only trusted proxies should be accepted. Otherwise the inferred issuer is wrong, or an attacker can spoof it.
3. Every node must see the same host names and path bases, so that all instances produce the same issuer.
4. Update relying parties. Each client's `Authority` should be its space URL, and APIs should validate `iss` against that space's issuer. Tokens issued before the fix carry the old shared `iss` and will stop validating, so users need to sign in again.
5. Signing keys: if you use `AddSigningCredential`, the key is still shared across spaces. Use per-space automatic keys with `AddOperationalStorage()` when you need cryptographic separation between spaces.
