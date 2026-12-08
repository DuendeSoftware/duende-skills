# CIBA notification and approval experience

## 1. Notification service

```csharp
using Duende.IdentityServer.Extensions;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;

public class PushCibaNotificationService(
    IPushSender push,
    IConfiguration config,
    ILogger<PushCibaNotificationService> logger) : IBackchannelAuthenticationUserNotificationService
{
    public async Task SendLoginRequestAsync(BackchannelUserLoginRequest request, CancellationToken ct = default)
    {
        var subjectId = request.Subject.GetSubjectId();
        var approvalUrl = $"{config["IdentityServer:IssuerUri"]}/ciba/approve";

        // NEVER include request.InternalId in the push: it is a sensitive handle.
        await push.SendAsync(subjectId, new PushMessage
        {
            Title = $"Sign-in request from {request.Client.ClientName ?? request.Client.ClientId}",
            Body = $"Confirm code: {request.BindingMessage}",
            Url = approvalUrl
        }, ct);

        logger.LogInformation("CIBA notification sent to {sub} for client {client}",
            subjectId, request.Client.ClientId);
    }
}
```

Registration:

```csharp
builder.Services.AddIdentityServer()
    // ...
    .AddBackchannelAuthenticationUserValidator<LoginHintUserValidator>()
    .AddBackchannelAuthenticationUserNotificationService<PushCibaNotificationService>();
builder.Services.AddSingleton<IPushSender, FcmPushSender>();
```

## 2. Approval page (`Pages/Ciba/Approve.cshtml.cs`)

```csharp
using Duende.IdentityServer.Events;
using Duende.IdentityServer.Extensions;
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;

[Authorize] // user must be signed in at IdentityServer
[ValidateAntiForgeryToken]
public class ApproveModel(
    IBackchannelAuthenticationInteractionService ciba,
    IEventService events) : PageModel
{
    public IEnumerable<BackchannelUserLoginRequest> Pending { get; private set; } = [];

    public async Task OnGetAsync(CancellationToken ct)
    {
        Pending = await ciba.GetPendingLoginRequestsForCurrentUserAsync(ct);
    }

    public async Task<IActionResult> OnPostAsync(string id, string decision, CancellationToken ct)
    {
        var request = await ciba.GetLoginRequestByInternalIdAsync(id, ct);
        if (request is null) return NotFound();

        // Ownership check: request must belong to the signed-in user
        if (request.Subject.GetSubjectId() != User.GetSubjectId()) return Forbid();

        if (decision == "approve")
        {
            var scopes = request.ValidatedResources.RawScopeValues; // original scopes only
            await ciba.CompleteLoginRequestAsync(new CompleteBackchannelLoginRequest(id)
            {
                ScopesValuesConsented = scopes,
                Description = "kiosk sign-in"
            }, ct);
            await events.RaiseAsync(new ConsentGrantedEvent(
                User.GetSubjectId(), request.Client.ClientId,
                request.ValidatedResources.RawScopeValues, scopes, rememberConsent: false));
        }
        else
        {
            await ciba.CompleteLoginRequestAsync(new CompleteBackchannelLoginRequest(id)
            {
                ScopesValuesConsented = null // deny
            }, ct);
            await events.RaiseAsync(new ConsentDeniedEvent(
                User.GetSubjectId(), request.Client.ClientId, request.ValidatedResources.RawScopeValues));
        }

        return RedirectToPage();
    }
}
```

```html
@page
@model ApproveModel
<h1>Pending sign-in requests</h1>
@foreach (var r in Model.Pending)
{
    <form method="post">
        <p><b>@(r.Client.ClientName ?? r.Client.ClientId)</b> — code <b>@r.BindingMessage</b></p>
        <p>Scopes: @string.Join(", ", r.ValidatedResources.RawScopeValues)</p>
        <input type="hidden" name="id" value="@r.InternalId" />
        <button name="decision" value="approve">Approve</button>
        <button name="decision" value="deny">Deny</button>
    </form>
}
```

## Security notes
- **`InternalId` is sensitive.** Never put it in the push, SMS or email. Use it only inside the authenticated page, and always reload the request from the server and check that it belongs to the current user before acting on it. Never trust a posted id on its own.
- **Binding message**: the user should compare the binding message on the kiosk with the one shown on their device before approving. This protects against requests started by someone else.
- **Scopes**: approve only scopes from the original request. The server rejects anything extra. Approving a subset is allowed.
- **Authentication**: the approval page needs an authenticated IdentityServer session, ideally with strong or multi-factor authentication, plus anti-forgery protection.
- **Audit**: raise `ConsentGrantedEvent` and `ConsentDeniedEvent`.
- **Lifetimes and storage**: keep `CibaLifetime` short and handle expired requests. The built-in notification service only logs, so replace it. Store pending requests in a durable operational store.
