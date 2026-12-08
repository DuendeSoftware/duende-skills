# Accepting IdP-initiated (unsolicited) SAML responses in IdentityServer (SP mode)

Use the built-in `AddSamlServiceProvider` handler as an external scheme. Unsolicited responses are **off by default**. When you turn them on you **must** set `IdpInitiatedCallbackUrl`, or startup validation fails.

## Registration

```csharp
builder.Services.AddAuthentication()
    .AddSamlServiceProvider("corporate-idp", options =>
    {
        options.SpEntityId = "https://identity.example.com";
        options.IdpEntityId = "https://idp.corp.example.com";
        options.SingleSignOnServiceUrl = "https://idp.corp.example.com/sso";

        // List: supports IdP certificate rollover
        options.SigningCertificatesBase64 = [currentIdpCertBase64, nextIdpCertBase64];

        options.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;

        // IdP-initiated SSO
        options.AllowUnsolicitedAuthnResponse = true;                 // default false
        options.IdpInitiatedCallbackUrl = "/ExternalLogin/Callback";  // required when the above is true

        options.MaxRelayStateLength = 1024; // default; larger RelayState is silently dropped
    });
```

With dynamic providers, the `SamlProvider` model has the same `AllowUnsolicitedAuthnResponse` / `IdpInitiatedCallbackUrl` properties. Note that it uses the singular `SigningCertificateBase64`.

## Callback handling

After processing the unsolicited response, the handler signs into the external cookie and redirects to `IdpInitiatedCallbackUrl`. The `relayState` item is only there if it was ≤ `MaxRelayStateLength`.

```csharp
public class Callback(IIdentityServerInteractionService interaction, IUserStore users) : PageModel
{
    public async Task<IActionResult> OnGet()
    {
        var result = await HttpContext.AuthenticateAsync(
            IdentityServerConstants.ExternalCookieAuthenticationScheme);
        if (!result.Succeeded)
            throw new InvalidOperationException("External authentication failed");

        var external = result.Principal!;
        var scheme = result.Properties!.Items["scheme"];          // "corporate-idp"
        result.Properties.Items.TryGetValue("returnUrl", out var returnUrl);
        result.Properties.Items.TryGetValue("relayState", out var relayState);

        // Find/provision the local user from the NameID / attributes
        var user = await users.FindOrProvisionAsync(scheme, external);

        await HttpContext.SignInAsync(new IdentityServerUser(user.SubjectId)
        {
            IdentityProvider = scheme,
            DisplayName = user.Name
        });
        await HttpContext.SignOutAsync(IdentityServerConstants.ExternalCookieAuthenticationScheme);

        // RelayState is UNTRUSTED input: never redirect to it blindly
        var target = SafeTarget(relayState) ?? SafeTarget(returnUrl) ?? "~/";
        return Redirect(target);
    }

    private string? SafeTarget(string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return null;
        // Allow local URLs, or IdentityServer authorize/SAML return URLs
        if (Url.IsLocalUrl(value) && interaction.IsValidReturnUrl(value)) return value;
        if (Url.IsLocalUrl(value)) return value;
        // Or map known keys to an allow-list: e.g. relayState "crm" → "/apps/crm"
        return AllowedTargets.TryGetValue(value, out var mapped) ? mapped : null;
    }

    private static readonly Dictionary<string, string> AllowedTargets = new()
    {
        ["portal"] = "/",
    };
}
```

## Security notes
- **IdP-initiated SSO is inherently open to CSRF / login injection.** An attacker can post a valid response to sign a victim in as the attacker. Only enable it if the corporate IdP really can't do SP-initiated. If it can, prefer SP-initiated: have the IdP portal link to an endpoint that starts a normal challenge.
- Treat RelayState as **untrusted**: open-redirect risk. Allow only local URLs or allow-listed values.
- Keep IdP signature validation strict, and keep both certificates in the list during rollover.
- Don't put large data in RelayState. Anything over `MaxRelayStateLength` is dropped silently.
