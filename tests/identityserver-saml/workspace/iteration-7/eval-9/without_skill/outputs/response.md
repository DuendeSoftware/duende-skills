# Accepting IdP-initiated (unsolicited) SAML SSO in an ASP.NET Core SP

A note first: Duende IdentityServer's built-in SAML support is the **IdP** side. It does not include a built-in SAML **SP** authentication handler for consuming assertions from an upstream IdP. To federate with a corporate SAML IdP as an external provider, use a SAML2 SP handler such as **Sustainsys.Saml2** (`Sustainsys.Saml2.AspNetCore2`) or the Rock Solid Knowledge (RSK) SAML component, and add it as an external authentication scheme.

## Example with Sustainsys.Saml2

```csharp
builder.Services.AddAuthentication()
    .AddSaml2("corp-saml", "Corporate SSO", options =>
    {
        options.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        options.SPOptions.EntityId = new EntityId("https://idsrv.example.com/Saml2");
        options.SPOptions.ReturnUrl = new Uri("https://idsrv.example.com/externallogin/callback");

        var idp = new IdentityProvider(new EntityId("https://corp-idp.example.com"), options.SPOptions)
        {
            MetadataLocation = "https://corp-idp.example.com/metadata",
            LoadMetadata = true,
            AllowUnsolicitedAuthnResponse = true,   // enables IdP-initiated SSO
            RelayStateUsedAsReturnUrl = false       // never trust RelayState as a redirect
        };
        options.IdentityProviders.Add(idp);
    });
```

## Handle the callback safely

```csharp
public async Task<IActionResult> Callback()
{
    var result = await HttpContext.AuthenticateAsync(IdentityServerConstants.ExternalCookieAuthenticationScheme);
    if (!result.Succeeded) return Unauthorized();

    var ext = result.Principal!;
    var issuer = ext.FindFirst(ClaimTypes.NameIdentifier)?.Issuer;
    if (issuer != "https://corp-idp.example.com") return Forbid();      // only the expected IdP

    var nameId = ext.FindFirstValue(ClaimTypes.NameIdentifier)!;
    var user = await _users.FindOrProvisionAsync("corp-saml", nameId, ext.Claims);

    await HttpContext.SignInAsync(new IdentityServerUser(user.SubjectId)
    {
        IdentityProvider = "corp-saml",
        AdditionalClaims = MapAllowedClaims(ext)
    });
    await HttpContext.SignOutAsync(IdentityServerConstants.ExternalCookieAuthenticationScheme);

    // Unsolicited: no trusted returnUrl. Use a fixed landing page or an allow-list.
    var returnUrl = "/";
    return LocalRedirect(returnUrl);
}
```

## Security notes for unsolicited responses

- There is no `InResponseTo` value, so CSRF and login-injection protection is weaker. Keep the risk small:
  - require signed assertions (or a signed response);
  - require valid audience/recipient/destination values and short validity windows;
  - enforce **replay detection** on assertion IDs, using a distributed cache when you run several nodes.
- Never redirect to a RelayState URL without checking it. Allow only local URLs or known client URLs (`LocalRedirect`, or `IIdentityServerInteractionService.IsValidReturnUrl`).
- Map claims from an allow-list, and don't trust role or admin claims blindly.
- Allow unsolicited responses only for this specific IdP, not globally.
