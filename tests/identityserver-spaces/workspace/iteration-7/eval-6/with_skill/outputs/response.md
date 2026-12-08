# Tenant branding in a Spaces deployment

## Don't use `acr_values=tenant:` to pick the space

The space is **resolved by the server** from the request origin or path (`UseSpaceResolution()`), validated against configured match patterns, before any UI code runs. `acr_values` comes from the client and is **untrusted**, and it **cannot select a space**. Branding should come from the space that has already been resolved. Inside a space, the tenant hint is only useful for optional sub-tenants. Even then, prefer the space ID when the space already identifies the tenant.

## Use `ISpaceContextAccessor`

The login, consent, logout and error pages are **shared** by all spaces. They run inside the resolved space and read that space's stores. Spaces have no built-in per-space branding, so you keep branding data yourself, keyed by space ID.

```csharp
using Duende.Spaces;

public sealed record Branding(string DisplayName, string LogoUrl, string PrimaryColor);

public interface IBrandingProvider { Task<Branding> GetAsync(CancellationToken ct); }

public sealed class SpaceBrandingProvider(
    ISpaceContextAccessor spaceContext,
    ISpaceStore spaceStore,
    IBrandingRepository repo) : IBrandingProvider   // scoped
{
    public async Task<Branding> GetAsync(CancellationToken ct)
    {
        var spaceId = spaceContext.GetSpaceIdOrDefault();      // SpaceId.Default if none
        var space = await spaceStore.TryGetSpace(spaceId, ct);  // null if disabled or deleted
        return await repo.FindAsync(spaceId, ct)
               ?? new Branding(space?.Name ?? "Sign in", "/img/default-logo.svg", "#333");
    }
}

builder.Services.AddScoped<IBrandingProvider, SpaceBrandingProvider>();
```

Login page model:

```csharp
public class Index(IBrandingProvider branding, IIdentityServerInteractionService interaction) : PageModel
{
    public Branding Brand { get; private set; } = default!;
    public async Task OnGet(string returnUrl, CancellationToken ct)
    {
        Brand = await branding.GetAsync(ct);
        var ctx = await interaction.GetAuthorizationContextAsync(returnUrl); // client is from this space
    }
}
```

```cshtml
<img src="@Model.Brand.LogoUrl" alt="@Model.Brand.DisplayName" />
<style>:root { --brand: @Model.Brand.PrimaryColor; }</style>
```

## Notes

- Middleware order: `UseForwardedHeaders()`, then `UseSpaceResolution()`, then `UseRouting()`, then `UseIdentityServer()`. Code after resolution can call `GetSpaceId()`. That method throws if no space was resolved, which is why the example uses `GetSpaceIdOrDefault()` as the safe variant.
- Branding storage is **not** space-aware automatically. Key it by `SpaceId`, or store it through `IStorageFactory`. You can also keep small values in the space's extended properties through `ISpaceAdmin`.
- `ISpaceStore` is cached, so a change may take up to about 30 seconds to show on other nodes.
- Static assets: serve per-tenant files from paths keyed by space ID. Never take a space name from a query string.
