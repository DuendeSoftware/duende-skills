# Consent configuration

## Required vs optional scopes

`Required = true` on a resource/scope means the consent UI renders it as non-deselectable and IdentityServer always includes it. `Emphasize` just highlights it.

```csharp
.AddInMemoryIdentityResources(new List<IdentityResource>
{
    new IdentityResources.OpenId(),               // always required
    new IdentityResources.Profile { Required = true },
    new IdentityResources.Email()
})
.AddInMemoryApiScopes(new List<ApiScope>
{
    new ApiScope("api1", "My API"),
    new ApiScope("marketing", "Marketing communications") { Required = false, Emphasize = false }
})
```

Add `"marketing"` to `web.app`'s `AllowedScopes`.

**Making "profile" truly mandatory:** `Required` only affects the UI; a tampered POST could omit it. Enforce it in your consent page: if the user deselects/omits a required scope, deny the request.

```csharp
var requiredScopes = request.ValidatedResources.Resources.IdentityResources.Where(r => r.Required).Select(r => r.Name)
    .Concat(request.ValidatedResources.Resources.ApiScopes.Where(s => s.Required).Select(s => s.Name));

if (Button == "no" || requiredScopes.Except(ScopesConsented).Any())
{
    await _interaction.DenyAuthorizationAsync(request, AuthorizationError.AccessDenied);
    return Redirect(ReturnUrl);   // flow fails: client gets error=access_denied
}

await _interaction.GrantConsentAsync(request, new ConsentResponse
{
    ScopesValuesConsented = ScopesConsented.Where(request.ValidatedResources.RawScopeValues.Contains),
    RememberConsent = RememberConsent
});
return Redirect(ReturnUrl);
```

If the user unchecks `marketing`, it's simply omitted from the granted scopes; tokens won't contain it and the client must handle that.

## "My consents" (revoke for web.app)

```csharp
[Authorize]
public class GrantsModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    private readonly IEventService _events;
    public GrantsModel(IIdentityServerInteractionService i, IEventService e) { _interaction = i; _events = e; }

    public IEnumerable<Grant> Grants { get; set; } = [];

    public async Task OnGet() => Grants = await _interaction.GetAllUserGrantsAsync();

    [ValidateAntiForgeryToken]
    public async Task<IActionResult> OnPostRevoke(string clientId)
    {
        // Only revoke for the current user; RevokeUserConsentAsync uses the signed-in subject
        await _interaction.RevokeUserConsentAsync(clientId); // e.g. "web.app"
        await _events.RaiseAsync(new GrantsRevokedEvent(User.GetSubjectId(), clientId));
        return RedirectToPage();
    }
}
```

```cshtml
@foreach (var g in Model.Grants) {
  <form method="post" asp-page-handler="Revoke">
    <input type="hidden" name="clientId" value="@g.ClientId" />
    @g.ClientId — @string.Join(", ", g.Scopes)
    <button>Revoke</button>
  </form>
}
```

`RevokeUserConsentAsync` removes remembered consent (and associated refresh tokens/reference tokens) for that subject+client, so the next login to `web.app` shows the consent screen again. Consent is only remembered when `RememberConsent = true` and `AllowRememberConsent` is true on the client.

## Client credentials

No. Consent is a user interaction on the authorize endpoint. A client-credentials client calls the token endpoint directly with no user, so `RequireConsent` has no effect and no consent prompt is ever shown. Authorization for M2M is controlled by the client's `AllowedScopes`.
