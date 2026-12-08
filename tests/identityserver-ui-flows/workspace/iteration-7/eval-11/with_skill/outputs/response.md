# Which authorize errors go to the client vs. the error page

That's by design. IdentityServer only redirects an error back to the client's `redirect_uri` when the request itself was validated well enough to trust that URI. Those "safe" errors are sent to the client (honoring the response mode: query/fragment/form_post) with `error`, `error_description` and `state`:

| Sent to client callback |
|---|
| `login_required` |
| `consent_required` |
| `interaction_required` |
| `account_selection_required` |
| `access_denied` |
| `temporarily_unavailable` |
| `unmet_authentication_requirements` (RFC 9470 step-up) |

Everything else shows **your error page** (`UserInteraction.ErrorUrl`, `errorId` param): `invalid_request`, `unauthorized_client`, `unsupported_response_type`, `invalid_scope`, `invalid_target`, `invalid_request_uri`, `invalid_request_object`, `request_uri_not_supported`, `server_error`, and any custom error code. Redirecting these could create an open redirect, because the client/redirect URI may not be trustworthy.

`prompt=none` with no session yields `login_required` (or `consent_required`/`interaction_required`), which is in the safe set — so it never touches the error page. That's what the spec requires: silent requests must not show UI.

## Can I change it?

No — the safe set is not configurable. What you can do:

1. **Handle it in the client.** For ASP.NET Core OIDC:

```csharp
options.Events.OnRemoteFailure = ctx =>
{
    if (ctx.Failure?.Message.Contains("login_required") == true)
    {
        ctx.HandleResponse();
        ctx.Response.Redirect("/login"); // fall back to interactive login
    }
    return Task.CompletedTask;
};
```
   SPAs (oidc-client-ts) should catch `login_required` from `signinSilent()` and then call `signinRedirect()`.

2. **Custom interaction logic**: a custom `AuthorizeInteractionResponseGenerator` can return an error by setting `InteractionResponse.Error` (and optional `ErrorDescription`; `IsError` is `Error != null`). It's routed by the same rule: a custom string goes to the error page; a safe code like `unmet_authentication_requirements` goes to the client.

```csharp
public class MyInteractionGenerator : AuthorizeInteractionResponseGenerator
{
    public MyInteractionGenerator(IdentityServerOptions o, IClock c, ILogger<AuthorizeInteractionResponseGenerator> l,
        IConsentService consent, IProfileService profile) : base(o, c, l, consent, profile) { }

    public override async Task<InteractionResponse> ProcessInteractionAsync(
        ValidatedAuthorizeRequest request, ConsentResponse? consent = null)
    {
        if (/* account locked */ false)
            return new InteractionResponse { Error = "access_denied", ErrorDescription = "Account locked" };
        return await base.ProcessInteractionAsync(request, consent);
    }
}

builder.Services.AddIdentityServer()
    .AddAuthorizeInteractionResponseGenerator<MyInteractionGenerator>();
```

3. **Diagnose error-page errors** via logs: the error page should show only the error code / request ID; full details are in IdentityServer logs at `Debug`.
