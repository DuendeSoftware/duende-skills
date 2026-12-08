# Consent page (Razor Pages)

IdentityServer redirects to `/consent` by default (configurable via `options.UserInteraction.ConsentUrl`). `web.app` has `RequireConsent = true`, so it will hit this page.

## Program.cs

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.UserInteraction.LoginUrl = "/Account/Login";
    options.UserInteraction.ConsentUrl = "/Consent";
})
```

Also set `AllowRememberConsent = true` (default) on clients and optionally `ConsentLifetime`.

## Pages/Consent/Index.cshtml.cs

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;

namespace IdentityServer.Pages.Consent;

[Authorize]
public class IndexModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    public IndexModel(IIdentityServerInteractionService interaction) => _interaction = interaction;

    public string? ClientName { get; set; }
    public List<ScopeVm> Scopes { get; set; } = new();

    [BindProperty] public string? ReturnUrl { get; set; }
    [BindProperty] public List<string> ScopesConsented { get; set; } = new();
    [BindProperty] public string? Button { get; set; }

    public record ScopeVm(string Name, string DisplayName, string? Description, bool Required, bool Emphasize);

    public async Task<IActionResult> OnGet(string returnUrl)
    {
        var context = await _interaction.GetAuthorizationContextAsync(returnUrl);
        if (context == null) return RedirectToPage("/Home/Error/Index"); // invalid returnUrl

        ReturnUrl = returnUrl;
        Build(context);
        return Page();
    }

    public async Task<IActionResult> OnPost()
    {
        // re-resolve the context: this also validates returnUrl
        var context = await _interaction.GetAuthorizationContextAsync(ReturnUrl);
        if (context == null) return RedirectToPage("/Home/Error/Index");

        if (Button == "no")
        {
            await _interaction.DenyAuthorizationAsync(context, AuthorizationError.AccessDenied);
        }
        else if (Button == "yes")
        {
            if (ScopesConsented.Count == 0)
            {
                ModelState.AddModelError("", "You must pick at least one permission");
                Build(context);
                return Page();
            }

            // required scopes cannot be unticked
            var required = context.ValidatedResources.ParsedScopes
                .Where(s => IsRequired(context, s.ParsedName)).Select(s => s.RawValue);
            var consented = ScopesConsented.Union(required).ToArray();

            await _interaction.GrantConsentAsync(context, new ConsentResponse
            {
                ScopesValuesConsented = consented,
                RememberConsent = true,
                Description = $"Consent from {Request.Headers.UserAgent}"
            });
        }
        else
        {
            return BadRequest();
        }

        // validated: context was non-null
        if (await _interaction.IsValidReturnUrl(ReturnUrl))
            return Redirect(ReturnUrl!);
        return Redirect("~/");
    }

    private static bool IsRequired(AuthorizationRequest ctx, string name) =>
        ctx.ValidatedResources.Resources.IdentityResources.Any(r => r.Name == name && r.Required) ||
        ctx.ValidatedResources.Resources.ApiScopes.Any(s => s.Name == name && s.Required);

    private void Build(AuthorizationRequest context)
    {
        ClientName = context.Client.ClientName ?? context.Client.ClientId;
        var res = context.ValidatedResources.Resources;

        Scopes.AddRange(res.IdentityResources.Select(r =>
            new ScopeVm(r.Name, r.DisplayName ?? r.Name, r.Description, r.Required, r.Emphasize)));

        foreach (var parsed in context.ValidatedResources.ParsedScopes)
        {
            var api = res.FindApiScope(parsed.ParsedName);
            if (api != null)
                Scopes.Add(new ScopeVm(parsed.RawValue, api.DisplayName ?? api.Name, api.Description, api.Required, api.Emphasize));
        }
        if (res.OfflineAccess)
            Scopes.Add(new ScopeVm("offline_access", "Offline Access", "Access when you're not present", false, true));
    }
}
```

## Pages/Consent/Index.cshtml

```html
@page
@model IdentityServer.Pages.Consent.IndexModel

<h1>@Model.ClientName is requesting your permission</h1>
<div asp-validation-summary="All"></div>
<form method="post">
    <input type="hidden" asp-for="ReturnUrl" />
    <ul>
    @foreach (var s in Model.Scopes)
    {
        <li>
            <input type="checkbox" name="ScopesConsented" value="@s.Name" checked disabled="@s.Required" />
            @if (s.Required) { <input type="hidden" name="ScopesConsented" value="@s.Name" /> }
            <strong>@s.DisplayName</strong> @(s.Required ? "(required)" : "") <small>@s.Description</small>
        </li>
    }
    </ul>
    <button name="Button" value="yes">Allow</button>
    <button name="Button" value="no">Deny</button>
</form>
```

Notes:
- `GrantConsentAsync` with `RememberConsent = true` persists the grant in the operational store (if the client allows remembering consent). Re-prompts still happen for new scopes, `offline_access`, parameterized scopes, or expiry.
- Omitting a `Required` scope causes `access_denied`.
- `DenyAuthorizationAsync(context, AuthorizationError.AccessDenied)` returns `access_denied` to the client's redirect URI.
- `returnUrl` is validated by `GetAuthorizationContextAsync` (null = invalid) plus `IsValidReturnUrl` before redirect.
