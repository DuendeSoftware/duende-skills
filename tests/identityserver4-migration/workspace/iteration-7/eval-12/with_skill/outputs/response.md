# Migrating the IdentityServer4 Quickstart UI (MVC controllers and views) to Duende

Your MVC-based Quickstart UI **keeps working** after the migration if you update the namespaces and the APIs. But Duende's current templates have moved on (Razor Pages, new flows), so you need to decide how far to go.

## What changed
- **Razor Pages instead of MVC:** Duende templates use `Pages/Account/Login`, `Pages/Consent`, and so on, instead of `Controllers/` + `Views/`.
- **New pages:** device flow, CIBA, server-side session management, dynamic identity providers, diagnostics and grants.
- **Namespaces** in `.cs` and `.cshtml` files.
- **v4 interaction API changes,** if your Quickstart predates v4.
- **CSS and JS** have been refreshed (newer Bootstrap, layout).

## Option 1 (recommended): start fresh and port your customizations
```bash
dotnet new install Duende.Templates
dotnet new duende-is-ui        # scaffolds Pages/ (Account, Consent, Device, Grants, ...) + wwwroot
```
Then:
1. Diff the new pages against your `AccountController`/`ConsentController` and views, and move your branding, extra fields and custom logic into the new PageModels and `.cshtml` files.
2. Delete `Controllers/AccountController.cs`, `ConsentController.cs`, `Views/Account/*` and `Views/Consent/*` (plus the Quickstart `TestUsers` if you don't use them).
3. Register Razor Pages:
```csharp
builder.Services.AddRazorPages();
...
app.MapRazorPages().RequireAuthorization(); // as in the template
```
   Keep `MapDefaultControllerRoute()` only if you still have MVC endpoints.
4. Check that the IdentityServer `UserInteraction` options (`LoginUrl = "/Account/Login"`, `LogoutUrl`, `ConsentUrl = "/consent"`, ...) match the new page routes.

## Option 2: incremental (heavy customizations)
Use a diff tool to compare your UI with the Duende template, and bring over changes one at a time (security fixes, new flows) while keeping MVC.

## Option 3: minimum to compile
1. **`_ViewImports.cshtml`:**
```cshtml
@using Duende.IdentityServer
@using Duende.IdentityServer.Models   @* if used *@
@addTagHelper *, Microsoft.AspNetCore.Mvc.TagHelpers
```
   Also fix any `@using IdentityServer4...` in individual views (`Views/Consent/Index.cshtml`, `Views/Account/LoggedOut.cshtml`, ...).
2. Controllers: `using IdentityServer4.*` → `using Duende.IdentityServer.*` (`.Services`, `.Stores`, `.Events`, `.Extensions`, `.Models`, `.Test`). Also `IdentityModel` → `Duende.IdentityModel`.
3. If the UI was written against IS4 v3, apply the v4 API changes:
   - `request.ClientId` → `request.Client.ClientId`
   - `request.ScopesRequested` → `request.ValidatedResources.RawScopeValues`
   - `_clientStore.IsPkceClientAsync(...)` → `context.IsNativeClient()`
   - `ConsentResponse.ScopesConsented` → `ScopesValuesConsented`
   - `GetAllUserConsentsAsync` → `GetAllUserGrantsAsync`
   - `HttpContext.SignInAsync(sub, name, props)` → `SignInAsync(new IdentityServerUser(sub) { DisplayName = name }, props)`
   - `ProcessLoginCallbackForOidc/WsFed/Saml2p` → `ProcessLoginCallback`
4. On v8, the interaction and store APIs take a `CancellationToken`. Pass `HttpContext.RequestAborted` where the compiler asks for it.

This gets you running, but you'll stay on the old layout and miss the new flows. Plan a later move to Option 1.

## Also
- `Startup.cs`: once you move to minimal hosting, keep `AddControllersWithViews()` for MVC or switch to `AddRazorPages()`.
- Test end to end: login, logout (front- and back-channel), consent, external providers, and errors.
