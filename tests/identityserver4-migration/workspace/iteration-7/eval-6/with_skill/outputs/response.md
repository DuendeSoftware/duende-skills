# Signing keys: replacing AddDeveloperSigningCredential when migrating to Duende

`AddDeveloperSigningCredential()` creates an RSA key and stores it in `tempkey.jwk` (or `tempkey.rsa` in older versions) in the content root. Your clients and APIs trust that key through the JWKS in the discovery document, and many of them cache it. Don't just remove the key. Look at the decision tree below first.

## Decision tree
1. **Can you restart or refresh every client and API at the same time, and can you accept that tokens already issued will become invalid?** Then remove the old key and let **automatic key management** create a new one. Everyone fetches the new JWKS from discovery.
2. **You can't (your case: production clients and APIs validate the current key):** keep the old key published for validation while new keys take over signing. Remove it once all tokens signed with it have expired and all caches have refreshed.

## Transition configuration (automatic key management, Standard add-on/Advanced)
```csharp
using System.Security.Cryptography;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

// Load the existing key from tempkey.jwk (or export it to a secure store first)
var jwk = new JsonWebKey(File.ReadAllText("tempkey.jwk"));
var oldKey = new SigningCredentials(jwk, jwk.Alg ?? SecurityAlgorithms.RsaSha256);

builder.Services.AddIdentityServer(options =>
    {
        options.LicenseKey = builder.Configuration["IdentityServer:LicenseKey"];
        options.KeyManagement.Enabled = true; // default
    })
    // Publish the old key in JWKS so tokens it signed still validate;
    // automatic key management signs new tokens with managed keys
    .AddValidationKey(new SecurityKeyInfo
    {
        Key = jwk,
        SigningAlgorithm = SecurityAlgorithms.RsaSha256
    })
    .AddEntityFrameworkOperationalStore(/* ... Keys table lives here */);
```
- The `Keys` table in `PersistedGrantDbContext` stores the managed keys, so you need to run the Duende EF migration.
- Keys are encrypted with ASP.NET Core Data Protection. Configure persistent key storage and set `SetApplicationName(...)`, or the managed keys become unreadable after a restart or redeploy.
- Once the access token and refresh/reference lifetimes have passed and clients have refreshed their JWKS cache, remove `AddValidationKey`.

If you'd rather keep signing with the same key for continuity (for example, some clients pin the `kid` or don't refresh JWKS), use `.AddSigningCredential(oldKey)` during the transition, then roll over to managed keys.

## Community or Lite edition (no automatic key management)
Use a static, properly protected credential instead of a developer key:
```csharp
builder.Services.AddIdentityServer()
    .AddSigningCredential(X509CertificateLoader.LoadPkcs12FromFile("signing.pfx", password))
    .AddValidationKey(oldJwk);   // keep the old key during the transition
```
Store the certificate in Key Vault or another secret store, not in the repo.

## Why it matters
- `tempkey.jwk` isn't meant for production. It's often lost on redeploys and containers, and it's shared in plain text.
- If the old key disappears from JWKS, every outstanding access token and id_token fails validation.

## Checklist
- [ ] Back up `tempkey.jwk`
- [ ] Run the EF migration (`Keys` table) and configure persistent Data Protection
- [ ] Deploy Duende with the old key as a validation key (or signing credential)
- [ ] Check `/.well-known/openid-configuration/jwks`: both the old and new `kid` should appear
- [ ] Wait for token lifetimes and caches to pass, then remove the old key
- [ ] Keep `IssuerUri` unchanged throughout
