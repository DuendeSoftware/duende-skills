# Error page

## Program.cs

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.UserInteraction.ErrorUrl = "/Home/Error";
    options.UserInteraction.ErrorIdParameter = "errorId";
})
```

## Pages/Home/Error/Index.cshtml.cs

```csharp
using Duende.IdentityServer.Models;
using Duende.IdentityServer.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc.RazorPages;

namespace IdentityServer.Pages.Error;

[AllowAnonymous]
public class Index : PageModel
{
    private readonly IIdentityServerInteractionService _interaction;
    private readonly ILogger<Index> _logger;

    public Index(IIdentityServerInteractionService interaction, ILogger<Index> logger)
    { _interaction = interaction; _logger = logger; }

    public string? Error { get; set; }
    public string? RequestId { get; set; }

    public async Task OnGet(string? errorId)
    {
        var message = await _interaction.GetErrorContextAsync(errorId);
        if (message != null)
        {
            Error = message.Error;          // e.g. "invalid_request", "unauthorized_client"
            RequestId = message.RequestId;  // correlate with server logs

            // Full details only to logs, never to the browser
            _logger.LogDebug(
                "IdentityServer error: {Error}, Description: {ErrorDescription}, Client: {ClientId}, RedirectUri: {RedirectUri}, RequestId: {RequestId}, DisplayMode: {DisplayMode}, UiLocales: {UiLocales}",
                message.Error, message.ErrorDescription, message.ClientId,
                message.RedirectUri, message.RequestId, message.DisplayMode, message.UiLocales);
        }
        else
        {
            RequestId = HttpContext.TraceIdentifier;
        }
    }
}
```

## Pages/Home/Error/Index.cshtml

```cshtml
@page "/Home/Error"
@model IdentityServer.Pages.Error.Index

<h1>Error</h1>
<p>Sorry, there was an error.</p>
@if (Model.Error != null)
{
    <p><strong>Error code:</strong> @Model.Error</p>
}
@if (Model.RequestId != null)
{
    <p><small>Request Id: @Model.RequestId</small></p>
}
```

`ErrorDescription` is intentionally not rendered: it may reveal internal configuration (client IDs, redirect URI mismatches, validation details) useful to an attacker. Support staff can look it up in logs using the request ID (enable `Debug` for this category in `appsettings.json` if needed).
