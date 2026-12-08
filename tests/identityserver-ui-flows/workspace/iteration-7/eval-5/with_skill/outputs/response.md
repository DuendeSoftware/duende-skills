# Error page

## Program.cs

```csharp
builder.Services.AddIdentityServer(options =>
    {
        options.UserInteraction.ErrorUrl = "/Home/Error";
        options.UserInteraction.ErrorIdParameter = "errorId"; // query string parameter name (default "errorId")
    })
    // ...
```

## Pages/Home/Error.cshtml.cs

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc.RazorPages;

namespace IdentityServer.Pages.Home;

[AllowAnonymous]
public class ErrorModel : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    private readonly ILogger<ErrorModel> _logger;

    public ErrorModel(IIdentityServerInteractionService interaction, ILogger<ErrorModel> logger)
    {
        _interaction = interaction;
        _logger = logger;
    }

    public string? Error { get; set; }
    public string? RequestId { get; set; }

    public async Task OnGet(string? errorId)
    {
        ErrorMessage? message = await _interaction.GetErrorContextAsync(errorId);

        if (message != null)
        {
            Error = message.Error;          // e.g. "invalid_request", "unauthorized_client"
            RequestId = message.RequestId;  // correlate with server logs

            // Full details only in logs, never in the UI
            _logger.LogDebug(
                "IdentityServer error {Error}: {ErrorDescription}. RequestId={RequestId}, ClientId={ClientId}, " +
                "RedirectUri={RedirectUri}, DisplayMode={DisplayMode}, UiLocales={UiLocales}",
                message.Error, message.ErrorDescription, message.RequestId, message.ClientId,
                message.RedirectUri, message.DisplayMode, message.UiLocales);
        }
        else
        {
            _logger.LogDebug("Error page requested with unknown or missing errorId {ErrorId}", errorId);
        }
    }
}
```

## Pages/Home/Error.cshtml

```html
@page
@model IdentityServer.Pages.Home.ErrorModel

<h1>Sorry, there was an error</h1>

@if (Model.Error != null)
{
    <p>Error code: <strong>@Model.Error</strong></p>
}
@if (Model.RequestId != null)
{
    <p>Request ID: <code>@Model.RequestId</code></p>
    <p>Please quote this ID if you contact support.</p>
}
```

Notes:
- `ErrorDescription` is intentionally **not** rendered: it may contain configuration details (client IDs, redirect URIs, scope names) useful to an attacker. It's logged at `Debug` only; ensure `appsettings.Development.json` sets `"IdentityServer.Pages.Home": "Debug"` (or `"Duende": "Debug"`) when diagnosing.
- Razor encodes the output, so no XSS from error codes.
- Only "unsafe" errors (e.g. `invalid_request`, `unauthorized_client`, `invalid_scope`, `server_error`, custom codes) land here; safe codes like `login_required`/`access_denied` go back to the client's `redirect_uri`.
