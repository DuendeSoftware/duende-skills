# Consent: required vs optional scopes, revocation, and M2M

## Configuration

```csharp
builder.Services.AddIdentityServer(options =>
    {
        options.UserInteraction.LoginUrl = "/Account/Login";
        options.UserInteraction.ConsentUrl = "/Consent";
    })
    .AddInMemoryClients(new List<Client>
    {
        new Client
        {
            ClientId = "web.app",
            ClientName = "Web Application",
            AllowedGrantTypes = GrantTypes.Code,
            RequirePkce = true,
            ClientSecrets = { new Secret("secret".Sha256()) },
            RedirectUris = { "https://app.example.com/signin-oidc" },
            PostLogoutRedirectUris = { "https://app.example.com/signout-callback-oidc" },
            AllowedScopes = { "openid", "profile", "email", "api1", "marketing" },
            RequireConsent = true,
            AllowRememberConsent = true,
            ConsentLifetime = (int)TimeSpan.FromDays(90).TotalSeconds
        },
        // spa.app ...
        new Client
        {
            ClientId = "m2m.worker",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret("m2m-secret".Sha256()) },
            AllowedScopes = { "api1" }
        }
    })
    .AddInMemoryIdentityResources(new List<IdentityResource>
    {
        new IdentityResources.OpenId(),                         // Required = true by default
        new IdentityResources.Profile { Required = true },      // mandatory: declining fails the flow
        new IdentityResources.Email()
    })
    .AddInMemoryApiScopes(new List<ApiScope>
    {
        new ApiScope("api1", "My API"),
        new ApiScope("marketing", "Marketing communications") { Required = false } // declinable
    })
```

### How it behaves
- **Required** (`profile`): if the consent response omits it, IdentityServer returns `access_denied` and the request fails. In the UI render it as a checked, disabled checkbox (plus hidden input) so it's always submitted.
- **Optional** (`marketing`): user can untick it; the flow succeeds and the access token simply doesn't contain `marketing` (API must handle its absence).
- With `RememberConsent = true` in the `ConsentResponse`, the grant is persisted in the operational store. The user is re-prompted when consent expired / none exists, a new scope is requested, `offline_access` is requested, a parameterized scope is used, or `AllowRememberConsent = false`. (Device flow consent is never remembered in v8.)

Consent page grant:

```csharp
await _interaction.GrantConsentAsync(context, new ConsentResponse
{
    ScopesValuesConsented = selectedScopes, // must include "openid" and "profile"
    RememberConsent = true
});
return Redirect(returnUrl); // after validating via context != null
```

## "My consents" – revoke for web.app

```csharp
// Pages/Grants/Index.cshtml.cs
[Authorize]
public class GrantsModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    private readonly IEventService _events;
    public GrantsModel(IIdentityServerInteractionService interaction, IEventService events)
    {
        _interaction = interaction; _events = events;
    }

    public IEnumerable<Grant> Grants { get; private set; } = [];

    public async Task OnGet() =>
        Grants = await _interaction.GetAllUserGrantsAsync();

    [ValidateAntiForgeryToken]
    public async Task<IActionResult> OnPostRevoke()
    {
        const string clientId = "web.app";
        await _interaction.RevokeUserConsentAsync(clientId);
        await _events.RaiseAsync(new GrantsRevokedEvent(User.GetSubjectId(), clientId));
        return RedirectToPage();
    }
}
```

```html
<form method="post" asp-page-handler="Revoke">
    <button>Revoke access for Web Application</button>
</form>
```

`RevokeUserConsentAsync` works for the **currently signed-in user** and removes **all** persisted grants for that user + client: remembered consent, reference tokens and refresh tokens. So web.app loses offline access too, and the next login re-prompts for consent.

## Machine-to-machine (client credentials)

No. Consent only applies to interactive, user-based authorization requests. Client credentials has no user and no browser, so there's never a consent prompt; `RequireConsent` is irrelevant. Access is governed solely by the client's `AllowedScopes` (here `api1`) — so keep that list minimal.
