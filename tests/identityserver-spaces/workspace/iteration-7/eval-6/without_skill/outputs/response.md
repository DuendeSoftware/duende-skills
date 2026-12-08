# Tenant branding on the login page

**Don't use `acr_values=tenant:...` for this.** That value comes from the client and anyone can change it in the authorize URL. In a Spaces deployment the space is already resolved from the URL (host or `/t/{name}`) by middleware, before your page runs. That resolved space is the authoritative tenant. If you trust `acr_values`, a user could show tenant B's branding on tenant A's login, or confuse which tenant they belong to.

Read the current space from the request context:

```csharp
public class LoginModel : PageModel
{
    private readonly ISpaceContextAccessor _space;   // resolved by Spaces middleware
    public LoginModel(ISpaceContextAccessor space) => _space = space;

    public SpaceBranding Branding { get; private set; } = default!;

    public async Task OnGet(string returnUrl)
    {
        var space = _space.Current ?? throw new InvalidOperationException("No space");
        Branding = await _brandingStore.GetAsync(space.Id); // logo, colors, name
    }
}
```

(If your version exposes the space differently, for example via `HttpContext.Features` or an `ISpaceAccessor`, use that. The principle is the same.)

Notes:
- Links and assets must respect PathBase (`~/`, `Url.Page`) so they stay inside `/t/{name}`.
- `IIdentityServerInteractionService.GetAuthorizationContextAsync(returnUrl)` returns the client, which lives in the same space. Use it for per-client tweaks, not for picking the tenant.
- If you still receive `acr_values tenant`, at most check it against the resolved space and reject it when they don't match.
