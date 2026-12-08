# UI when migrating to Duende IdentityServer

The IdentityServer4 Quickstart UI (MVC controllers + views) isn't a package; it's code in your project, so it migrates with you. You have two options.

## Option A: Keep and port your MVC UI (minimum change)
1. Replace namespaces in controllers and helpers:
   - `IdentityServer4` → `Duende.IdentityServer`
   - `IdentityServer4.Services` → `Duende.IdentityServer.Services`
   - `IdentityServer4.Models`, `.Stores`, `.Events`, `.Extensions`, `.Validation`, `.Test` likewise.
2. `_ViewImports.cshtml`:
```cshtml
@using Duende.IdentityServer
@using Duende.IdentityServer.Models
@using IdentityServerMigrationSample
@addTagHelper *, Microsoft.AspNetCore.Mvc.TagHelpers
```
   and any `@using IdentityServer4...` inside individual views.
3. Fix API differences you may hit:
   - `context.ClientId` → `context.Client.ClientId` on `AuthorizationRequest` (already in IS4 v4).
   - `ScopesValidated`/`ValidatedResources` APIs on consent (`context.ValidatedResources.Resources`, `ParsedScopes`).
   - `IsNativeClient()` extension and `LoadingPage` helpers live in the Quickstart code itself.
   - `ConsentResponse.Denied` → `DenyAuthorization(context, AuthorizationError.AccessDenied)`.
   - `HttpContext.SignInAsync(IdentityServerUser)` stays the same; `IdentityServerUser` in `Duende.IdentityServer`.
4. Keep MVC registered:
```csharp
services.AddControllersWithViews();
...
app.UseEndpoints(e => e.MapDefaultControllerRoute());
```
   (Your Startup currently has `MapDefaultControllerRoute` but no `AddControllersWithViews()` — make sure it's registered.)
5. `wwwroot` assets (bootstrap/jquery) and `app.UseStaticFiles()`.

## Option B: Adopt the Duende template UI (recommended long term)
Duende's templates use **Razor Pages** (`Pages/Account/Login`, `Pages/Consent`, `Pages/Logout`, `Pages/Grants`, `Pages/Diagnostics`, `Pages/Ciba`, `Pages/Device`, server-side sessions page).
```bash
dotnet new install Duende.Templates
dotnet new duende-is-ui      # (older templates: isui) in the project folder
```
Then:
```csharp
builder.Services.AddRazorPages();
...
app.MapRazorPages().RequireAuthorization();
```
Delete the old `Controllers/Account*`, `Controllers/Consent*`, `Views/Account`, `Views/Consent`, and Quickstart helper classes; re-apply your customisations (branding, external providers, extra fields) to the Razor Pages. Check `options.UserInteraction.LoginUrl/LogoutUrl/ConsentUrl` — defaults are `/Account/Login`, `/Account/Logout`, `/Consent`, which match the Razor Pages routes.

## Either way
- Test login, logout (incl. front/back channel and `PostLogoutRedirectUri`), consent, external providers, error page.
- Anti-forgery and cookie settings (SameSite) — check behind HTTPS.
