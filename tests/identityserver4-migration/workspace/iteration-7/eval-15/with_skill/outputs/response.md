# Google, WS-Federation and Sustainsys SAML2P after migrating to Duende

IdentityServer itself doesn't care which external handlers you use. They're ordinary ASP.NET Core authentication schemes, and Duende calls them the same way IS4 did. The risk is the **.NET framework jump** (netcoreapp3.1 → net10.0 for Duende v8): handlers built against ASP.NET Core 3.1 are out of date and may fail to load or behave differently at runtime. So yes, they can keep working, but only after you update them.

| Provider | Action |
|---|---|
| **Google** (`Microsoft.AspNetCore.Authentication.Google`) | Update the package to 10.0.x to match the framework. The `AddGoogle(...)` API is unchanged. Check the redirect URI (`/signin-google`) in Google Cloud Console if the host or URL changes. |
| **WS-Federation / Azure AD** (`Microsoft.AspNetCore.Authentication.WsFederation`) | Update to 10.0.x. Check `MetadataAddress`/`Wtrealm`. For Entra ID, consider moving to OIDC (`AddOpenIdConnect` or Microsoft.Identity.Web), which is the recommended protocol for Azure AD. |
| **SAML2P** (Sustainsys.Saml2) | Upgrade to a current `Sustainsys.Saml2.AspNetCore2` release that supports .NET 10 (the major versions have API and config changes, so read their release notes). Re-test the certificates, metadata and ACS URL (`/Saml2/Acs`). Note: Duende v8 has **built-in SAML 2.0 IdP** support, which makes IdentityServer the SAML *identity provider*. You still need Sustainsys if you are a SAML *service provider* to an upstream IdP. |

Example registration (minimal hosting):
```csharp
builder.Services.AddAuthentication()
    .AddGoogle("Google", o =>
    {
        o.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        o.ClientId = builder.Configuration["Google:ClientId"]!;
        o.ClientSecret = builder.Configuration["Google:ClientSecret"]!;
    })
    .AddWsFederation("aad-wsfed", o =>
    {
        o.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        o.MetadataAddress = builder.Configuration["WsFed:Metadata"];
        o.Wtrealm = builder.Configuration["WsFed:Realm"];
    })
    .AddSaml2("saml", o =>
    {
        o.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        // Sustainsys options: SPOptions.EntityId, IdentityProviders.Add(...)
    });
```
`IdentityServerConstants` now comes from `Duende.IdentityServer`.

## Also check
- **Callback handling in the UI:** IS4 v3 had `ProcessLoginCallbackForOidc/WsFed/Saml2p`. v4 and later (and Duende) use a single `ProcessLoginCallback`. Update `ExternalController` or the Duende `ExternalLogin/Callback` page accordingly.
- **Custom handlers:** the `IAuthenticationHandler` methods are stable, but constructors have changed. For example, `ISystemClock` is obsolete and replaced by `TimeProvider`, and `RemoteAuthenticationHandler` constructor overloads have changed. Recompile and fix.
- **Data Protection:** correlation and state cookies are protected with it. Keep the application name stable.
- **Reverse proxies and host changes:** the callback URLs must still match what's registered with Google, Entra and the SAML IdP.
- **Dynamic providers:** Duende can load OIDC providers from the database (`IdentityProviders` table), which can replace hard-coded schemes.

## How to verify
1. Run the **Migration Analysis Tool** on IS4 first. It lists every registered scheme and flags the non-Microsoft ones, such as Sustainsys.
2. After the migration, test each external login **end to end**: challenge, callback, claims mapping, user provisioning and sign-out. A missing or incompatible handler only fails at runtime, when a user picks that provider.
