# Consent page (Razor Pages)

## Program.cs

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.UserInteraction.LoginUrl = "/Account/Login";
    options.UserInteraction.ConsentUrl = "/Consent";
    options.UserInteraction.ConsentReturnUrlParameter = "returnUrl";
})
```

## Pages/Consent/Index.cshtml.cs

```csharp
using Duende.IdentityServer.Events;
using Duende.IdentityServer.Extensions;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using Duende.IdentityServer.Validation;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;

namespace IdentityServer.Pages.Consent;

[Authorize]
public class Index : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    private readonly IEventService _events;

    public Index(IIdentityServerInteractionService interaction, IEventService events)
    { _interaction = interaction; _events = events; }

    public string? ClientName { get; set; }
    public List<ScopeVm> IdentityScopes { get; set; } = new();
    public List<ScopeVm> ApiScopes { get; set; } = new();

    [BindProperty] public string? ReturnUrl { get; set; }
    [BindProperty] public List<string> ScopesConsented { get; set; } = new();
    [BindProperty] public string? Button { get; set; }

    public record ScopeVm(string Value, string DisplayName, string? Description, bool Required, bool Emphasize);

    public async Task<IActionResult> OnGet(string returnUrl)
    {
        ReturnUrl = returnUrl;
        var request = await _interaction.GetAuthorizationContextAsync(returnUrl);
        if (request == null) return RedirectToPage("/Home/Error/Index");
        Build(request);
        return Page();
    }

    public async Task<IActionResult> OnPost()
    {
        var request = await _interaction.GetAuthorizationContextAsync(ReturnUrl);
        if (request == null) return RedirectToPage("/Home/Error/Index"); // invalid returnUrl -> no redirect

        if (Button == "no")
        {
            await _interaction.DenyAuthorizationAsync(request, AuthorizationError.AccessDenied);
            await _events.RaiseAsync(new ConsentDeniedEvent(User.GetSubjectId(), request.Client.ClientId, request.ValidatedResources.RawScopeValues));
            return Redirect(ReturnUrl!);
        }

        if (Button == "yes")
        {
            // always include required scopes
            var required = request.ValidatedResources.ParsedScopes
                .Where(s => IsRequired(request, s.RawValue)).Select(s => s.RawValue);
            var scopes = ScopesConsented.Union(required)
                .Where(s => request.ValidatedResources.RawScopeValues.Contains(s)) // no tampering
                .ToList();

            if (!scopes.Any())
            {
                ModelState.AddModelError("", "You must pick at least one permission");
                Build(request);
                return Page();
            }

            var grant = new ConsentResponse
            {
                RememberConsent = true,
                ScopesValuesConsented = scopes
            };
            await _interaction.GrantConsentAsync(request, grant);
            await _events.RaiseAsync(new ConsentGrantedEvent(User.GetSubjectId(), request.Client.ClientId,
                request.ValidatedResources.RawScopeValues, scopes, true));

            return Redirect(ReturnUrl!); // validated: came from a real authorization context
        }

        Build(request);
        return Page();
    }

    private static bool IsRequired(AuthorizationRequest r, string scope)
        => scope == "openid"
        || r.ValidatedResources.Resources.IdentityResources.Any(x => x.Name == scope && x.Required)
        || r.ValidatedResources.Resources.ApiScopes.Any(x => x.Name == scope && x.Required);

    private void Build(AuthorizationRequest request)
    {
        ClientName = request.Client.ClientName ?? request.Client.ClientId;
        IdentityScopes = request.ValidatedResources.Resources.IdentityResources
            .Select(x => new ScopeVm(x.Name, x.DisplayName ?? x.Name, x.Description, x.Required || x.Name == "openid", x.Emphasize)).ToList();
        ApiScopes = request.ValidatedResources.ParsedScopes
            .Select(p => (p, s: request.ValidatedResources.Resources.FindApiScope(p.ParsedName)))
            .Where(t => t.s != null)
            .Select(t => new ScopeVm(t.p.RawValue, t.s!.DisplayName ?? t.s.Name, t.s.Description, t.s.Required, t.s.Emphasize)).ToList();
        if (request.ValidatedResources.Resources.OfflineAccess)
            ApiScopes.Add(new ScopeVm("offline_access", "Offline Access", "Access when you're not present", false, true));
        if (!ScopesConsented.Any())
            ScopesConsented = IdentityScopes.Concat(ApiScopes).Select(s => s.Value).ToList();
    }
}
```

## Pages/Consent/Index.cshtml

```cshtml
@page
@model IdentityServer.Pages.Consent.Index

<h1>@Model.ClientName is requesting your permission</h1>
<form method="post">
    <input type="hidden" asp-for="ReturnUrl" />
    <div asp-validation-summary="All"></div>
    <h3>Personal information</h3>
    @foreach (var s in Model.IdentityScopes) {
        <label>
          <input type="checkbox" name="ScopesConsented" value="@s.Value"
                 checked="@Model.ScopesConsented.Contains(s.Value)" disabled="@s.Required" />
          @if (s.Required) { <input type="hidden" name="ScopesConsented" value="@s.Value" /> }
          <strong>@s.DisplayName</strong> @s.Description
        </label><br/>
    }
    <h3>Application access</h3>
    @foreach (var s in Model.ApiScopes) {
        <label>
          <input type="checkbox" name="ScopesConsented" value="@s.Value"
                 checked="@Model.ScopesConsented.Contains(s.Value)" disabled="@s.Required" />
          @if (s.Required) { <input type="hidden" name="ScopesConsented" value="@s.Value" /> }
          <strong>@s.DisplayName</strong> @s.Description
        </label><br/>
    }
    <button name="Button" value="yes">Yes, allow</button>
    <button name="Button" value="no">No, deny</button>
</form>
```

The returnUrl is only redirected to after `GetAuthorizationContextAsync` returns a non-null context, which guarantees it's a valid IdentityServer authorize callback (no open redirect).
