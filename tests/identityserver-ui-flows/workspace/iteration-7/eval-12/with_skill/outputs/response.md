# Skipping the login page: `acr_values=idp:Google`

## Client side

Send the identity provider hint in `acr_values`:

```
GET /connect/authorize?client_id=spa.app&response_type=code&scope=openid profile api1
    &redirect_uri=https://spa.example.com/callback&code_challenge=...&code_challenge_method=S256
    &acr_values=idp:Google
```

oidc-client-ts:

```js
await userManager.signinRedirect({ acr_values: "idp:Google" });
```

ASP.NET Core / BFF:

```csharp
options.Events.OnRedirectToIdentityProvider = ctx =>
{
    ctx.ProtocolMessage.AcrValues = "idp:Google";
    return Task.CompletedTask;
};
```

Values are space separated, so you can combine: `idp:Google tenant:acme`.

## Server side – what the login page must do

IdentityServer parses the hint into `AuthorizationRequest.IdP` (removing it from `AcrValues`) but does **not** redirect for you and doesn't verify the scheme exists. Your login page does that:

```csharp
public async Task<IActionResult> OnGet(string? returnUrl)
{
    var context = await _interaction.GetAuthorizationContextAsync(returnUrl);

    if (context?.IdP != null)
    {
        if (context.IdP == IdentityServerConstants.LocalIdentityProvider)
        {
            // idp:local is reserved: show only the local form
            EnableLocalLoginOnly = true;
            return Page();
        }

        // also resolves dynamic providers
        if (await _schemeProvider.GetSchemeAsync(context.IdP) != null)
        {
            return RedirectToPage("/ExternalLogin/Challenge",
                new { scheme = context.IdP, returnUrl });
        }
    }

    await BuildModelAsync(returnUrl); // normal UI
    return Page();
}
```

The Challenge page validates `returnUrl`, stores `scheme`/`returnUrl` in `AuthenticationProperties.Items` and calls `Challenge(props, "Google")`; the callback signs in with `IdentityProvider = "Google"`, deletes the external cookie, and redirects to `returnUrl`. The Duende quickstart UI already implements this.

Make sure Google is registered:

```csharp
builder.Services.AddAuthentication()
    .AddGoogle("Google", o =>
    {
        o.SignInScheme = IdentityServerConstants.ExternalCookieAuthenticationScheme;
        o.ClientId = builder.Configuration["Google:ClientId"]!;
        o.ClientSecret = builder.Configuration["Google:ClientSecret"]!;
    });
```

## Gotchas
- If `spa.app` has `IdentityProviderRestrictions` that don't include `Google`, the hint is silently dropped (`context.IdP` is null, no error) and the normal login UI shows.
- If the user already has a session from a different IdP, IdentityServer shows the login page again rather than reusing it.
- The hint is untrusted client input; it only selects a provider the client is allowed to use.
