# Fixing the middleware order

**What's wrong:** `UseIdentityServer()` runs before `UseRouting()`. IdentityServer's endpoints and the authentication middleware it registers need routing information to be available, and endpoint-aware middleware (authorization) must come after routing. Also, `UseIdentityServer()` already calls `UseAuthentication()` internally, so the extra `UseAuthentication()` is redundant.

**Correct order:**

```csharp
var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients);

var app = builder.Build();

app.UseStaticFiles();      // if you have UI
app.UseRouting();
app.UseIdentityServer();   // includes UseAuthentication()
app.UseAuthorization();

app.MapGet("/", () => "Hello World!");
app.Run();
```

Order rule: StaticFiles → Routing → (CORS) → IdentityServer → Authorization → endpoints.
