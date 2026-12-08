# CIBA notification and approval experience

## Notification service

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;

public class PushCibaNotificationService : IBackchannelAuthenticationUserNotificationService
{
    private readonly IPushSender _push;
    private readonly IConfiguration _config;
    private readonly ILogger<PushCibaNotificationService> _logger;

    public PushCibaNotificationService(IPushSender push, IConfiguration config,
        ILogger<PushCibaNotificationService> logger)
    { _push = push; _config = config; _logger = logger; }

    public async Task SendLoginRequestAsync(BackchannelUserLoginRequest request)
    {
        var sub = request.Subject.FindFirst("sub")!.Value;
        var baseUrl = _config["IdentityServer:IssuerUri"];
        var url = $"{baseUrl}/Ciba?id={Uri.EscapeDataString(request.InternalId)}";

        var text = $"{request.Client.ClientName ?? request.Client.ClientId} requests sign-in." +
                   (request.BindingMessage is { Length: > 0 } m ? $" Code: {m}" : "");

        await _push.SendAsync(sub, text, url);
        _logger.LogInformation("CIBA notification sent for request {Id}", request.InternalId);
    }
}
```

## Registration

```csharp
builder.Services.AddIdentityServer()
    // ...
    .AddBackchannelAuthenticationUserValidator<LoginHintUserValidator>();

builder.Services.AddTransient<IBackchannelAuthenticationUserNotificationService, PushCibaNotificationService>();
builder.Services.AddSingleton<IPushSender, MyPushSender>();
```

## Approval page: `Pages/Ciba/Index.cshtml.cs`

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;

[Authorize]   // the user must be signed in to IdentityServer
public class CibaModel : PageModel
{
    private readonly IBackchannelAuthenticationInteractionService _ciba;
    public CibaModel(IBackchannelAuthenticationInteractionService ciba) => _ciba = ciba;

    public IEnumerable<BackchannelUserLoginRequest> Pending { get; private set; } = [];
    public BackchannelUserLoginRequest? Selected { get; private set; }

    public async Task<IActionResult> OnGetAsync(string? id)
    {
        // Only the current user's pending requests
        Pending = await _ciba.GetPendingLoginRequestsForCurrentUserAsync();

        if (id is not null)
        {
            Selected = await LoadOwnedAsync(id);
            if (Selected is null) return NotFound();
        }
        return Page();
    }

    public async Task<IActionResult> OnPostAsync(string id, string decision)
    {
        var request = await LoadOwnedAsync(id);
        if (request is null) return NotFound();

        if (decision == "approve")
        {
            await _ciba.CompleteLoginRequestAsync(new CompleteBackchannelLoginRequest(request.InternalId)
            {
                // Approve exactly what was requested, never values from the form
                ScopesValuesConsented = request.ValidatedResources.RawScopeValues,
                Subject = User,           // the signed-in user's principal
                SessionId = null
            });
        }
        else
        {
            // Deny: complete with no scopes
            await _ciba.CompleteLoginRequestAsync(new CompleteBackchannelLoginRequest(request.InternalId));
        }

        return RedirectToPage();
    }

    private async Task<BackchannelUserLoginRequest?> LoadOwnedAsync(string id)
    {
        var request = await _ciba.GetLoginRequestByInternalIdAsync(id);
        if (request is null) return null;

        var currentSub = User.FindFirst("sub")?.Value;
        var requestSub = request.Subject.FindFirst("sub")?.Value;
        return currentSub is not null && currentSub == requestSub ? request : null;
    }
}
```

## `Index.cshtml`

```cshtml
@page
@model CibaModel
<h1>Pending sign-in requests</h1>
@foreach (var r in Model.Pending)
{
    <div>
        <strong>@(r.Client.ClientName ?? r.Client.ClientId)</strong>
        <span>Binding message: @r.BindingMessage</span>
        <span>Scopes: @string.Join(", ", r.ValidatedResources.RawScopeValues)</span>
        <form method="post">
            <input type="hidden" name="id" value="@r.InternalId" />
            <button name="decision" value="approve">Approve</button>
            <button name="decision" value="deny">Deny</button>
        </form>
    </div>
}
```

Razor Pages add an antiforgery token to the form automatically.

## Security-sensitive points
- **Ownership check**: anyone who obtains an internal ID could try to approve someone else's request. Always compare the request's `sub` with the signed-in user's `sub`.
- **Require authentication**, ideally with step-up or MFA, before the user can approve. The push link must not log the user in by itself.
- **Binding message**: show it so the user can confirm it matches the kiosk screen. This protects against approving a request they didn't start.
- **Scopes**: approve `request.ValidatedResources.RawScopeValues` from the server-side request. Never take them from posted form data.
- Use antiforgery protection and HTTPS, and don't put sensitive data in the push payload.
- Requests expire after `CibaLifetime`, so handle requests that are not found.
- Log approvals and denials for audit.
