# Blazor Server token expiry

**What's happening:** In Blazor Server, after the initial HTTP request the app runs over a SignalR circuit. `HttpContext` is unavailable (or stale) there, and the auth cookie cannot be rewritten. The default user token management stores tokens in the cookie via `HttpContext`, so refreshed tokens can't be persisted, or the handler uses the original expired token → 401s.

**Fix:** use Duende.AccessTokenManagement's Blazor Server support: store tokens server-side and resolve the user from `AuthenticationStateProvider`.

```csharp
using Duende.AccessTokenManagement.OpenIdConnect;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddRazorComponents().AddInteractiveServerComponents();

builder.Services.AddAuthentication(o =>
    {
        o.DefaultScheme = "cookie";
        o.DefaultChallengeScheme = "oidc";
    })
    .AddCookie("cookie")
    .AddOpenIdConnect("oidc", o =>
    {
        o.Authority = "https://sts.example.com";
        o.ClientId = "webapp";
        o.ClientSecret = "secret";
        o.ResponseType = "code";
        o.Scope.Add("invoice");
        o.Scope.Add("offline_access");
        o.SaveTokens = true;
    });
builder.Services.AddAuthorization();
builder.Services.AddCascadingAuthenticationState();

builder.Services.AddOpenIdConnectAccessTokenManagement()
    .AddBlazorServerAccessTokenManagement<ServerSideTokenStore>();

builder.Services.AddDistributedMemoryCache(); // or Redis in production

builder.Services.AddUserAccessTokenHttpClient("invoices",
    configureClient: c => c.BaseAddress = new Uri("https://api.example.com/invoices/"));

var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();
app.UseAntiforgery();
app.MapGet("/", () => "Hello World");
app.Run();
```

Server-side store (persist in a DB/distributed cache in production):

```csharp
public class ServerSideTokenStore(IDistributedCache cache) : IUserTokenStore
{
    // Key by user "sub" (and session id); implement StoreTokenAsync,
    // GetTokenAsync, ClearTokenAsync serializing UserToken to the cache.
}
```

Also seed the store at login: handle `OnTokenValidated` in the OIDC options (or rely on the library which stores on sign-in via the store) so tokens are available in the circuit. In components, inject `IHttpClientFactory` and call `CreateClient("invoices")` — never `IHttpContextAccessor`.
