# Fixing the pipeline order

Current: `UseIdentityServer → UseRouting → UseAuthentication → UseAuthorization`

Problems:
1. **`UseIdentityServer` before `UseRouting`** – routing must run first so endpoint info is available to IdentityServer and subsequent middleware.
2. **`UseAuthentication` is redundant** – `UseIdentityServer()` already calls `UseAuthentication()` internally. Not harmful, but remove it.
3. `UseAuthorization` must come *after* `UseIdentityServer` (it does now, keep it – the Duende UI requires it).

Correct order:
```csharp
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();

app.UseStaticFiles();     // 1
app.UseRouting();         // 2
app.UseIdentityServer();  // 3 (includes authentication)
app.UseAuthorization();   // 4

app.MapGet("/", () => "Hello World!");  // or MapDefaultControllerRoute / MapRazorPages
app.Run();
```
If behind a proxy, `app.UseForwardedHeaders()` goes first, before all of these.
