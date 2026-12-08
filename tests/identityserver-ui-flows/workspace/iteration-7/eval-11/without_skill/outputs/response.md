# Errors: client callback vs. error page

**Rule of thumb:** IdentityServer only redirects an error back to the client when it has *validated* the `client_id` and `redirect_uri` — otherwise sending the browser to an unverified URL would be an open redirect.

- **Error page** (`UserInteraction.ErrorUrl`): the request itself is invalid/untrusted — unknown client, invalid/unregistered `redirect_uri`, malformed request where the redirect target can't be trusted, disabled client, etc. The user sees your page; you read details via `GetErrorContextAsync(errorId)`.
- **Back to client** (`redirect_uri?error=...`): the request is valid but can't be satisfied — `login_required`, `consent_required`, `interaction_required`, `account_selection_required` (all from `prompt=none`), `access_denied` (from `DenyAuthorizationAsync`), invalid scope, unsupported response type, etc.

`prompt=none` means "no UI may be shown", so by spec (OIDC Core 3.1.2.6) a missing session *must* return `login_required` to the client. That's correct behavior — the client should handle it (e.g. fall back to an interactive login).

## Can I change it?

Partially. Some protocol errors can be routed to your error page:

```csharp
builder.Services.AddIdentityServer(options =>
{
    options.UserInteraction.ErrorUrl = "/Home/Error";
    options.UserInteraction.ErrorIdParameter = "errorId";
    // Show these errors on the IdentityServer error page instead of returning to the client
    // options.UserInteraction.PromptValuesSupported ... (n/a)
});
```

Duende IdentityServer has an `IdentityServerOptions.UserInteraction` setting for this in newer versions (e.g. `AllowOriginInReturnUrl`, and error-redirect behavior); in the authorize pipeline you can also customize via a custom `IAuthorizeInteractionResponseGenerator` or a custom `IAuthorizeResponseGenerator`. But for `prompt=none` you should **not** change it: showing UI violates the spec and would break silent-renew/iframe scenarios (the error page would render inside a hidden iframe). Handle `login_required` in the client instead.
