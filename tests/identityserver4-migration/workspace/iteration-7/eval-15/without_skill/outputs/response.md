# External providers after migrating to Duende IdentityServer

Short answer: **yes**, generally. External providers are plain ASP.NET Core authentication handlers; IdentityServer doesn't own them. What matters is that the handler packages are available for your new target framework (.NET 8).

## Google
- `Microsoft.AspNetCore.Authentication.Google` → update to 8.x. Config unchanged:
```csharp
builder.Services.AddAuthentication()
    .AddGoogle("Google", o =>
    {
        o.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        o.ClientId = builder.Configuration["Google:ClientId"];
        o.ClientSecret = builder.Configuration["Google:ClientSecret"];
    });
```
- `IdentityServerConstants` namespace now `Duende.IdentityServer`.
- Verify the redirect URI (`/signin-google`) still matches the public URL after any hosting change.

## WS-Federation (Azure AD)
- `Microsoft.AspNetCore.Authentication.WsFederation` 8.x — works. Consider switching Azure AD to OpenID Connect (`AddOpenIdConnect` or Microsoft.Identity.Web), which is the recommended protocol for Entra ID.
- Keep `SignInScheme` = external cookie, `Wtrealm`, `MetadataAddress`.

## SAML2P with Sustainsys.Saml2
- Use `Sustainsys.Saml2.AspNetCore2` version that supports .NET 8 (v2.x supports netstandard2/.NET 6+; v3 preview targets newer .NET). Check its release notes; the API is the same.
- Your custom handler code: recompile and fix any namespace changes (`IdentityServer4` → `Duende.IdentityServer`).
- Note Sustainsys has its own licensing for newer versions; check terms.
- Signing/decryption certificates must be available on the new host.
- Alternative: Duende IdentityServer's SAML capabilities via partners (e.g. Rock Solid Knowledge SAML2P component) if you need IdP-side SAML; Sustainsys is SP-side (inbound), which is what you have.

## Things to check in all cases
- The external callback in your Quickstart UI (`ExternalController.Callback`) — port namespaces; logic stays the same (`AuthenticateAsync(ExternalCookieAuthenticationScheme)`, find/provision user, `SignInAsync(IdentityServerUser)`, `SignOutAsync(external)`).
- Sign-in scheme constant: `IdentityServerConstants.ExternalCookieAuthenticationScheme` (unchanged value `idsrv.external`).
- Cookie SameSite: external callbacks are cross-site POSTs (WS-Fed, SAML POST binding) — ensure `SameSite=None; Secure` on the external/correlation cookies and HTTPS.
- Reverse proxy/forwarded headers so callback URLs are correct.
- Data Protection: correlation/state cookies are protected; share key ring across instances.

## Optional: dynamic providers
Duende IdentityServer adds **dynamic identity providers** (store OIDC providers in the `IdentityProviders` table, configured at runtime). Google could move there (via OIDC); WS-Fed and SAML can be added with custom dynamic provider types. Requires Enterprise edition. Not needed to keep things working.
