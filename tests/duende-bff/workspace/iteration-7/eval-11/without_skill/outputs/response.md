# Blazor WASM with BFF

Packages:
- **Server:** `Duende.BFF`, `Duende.BFF.Blazor`
- **Client (WASM):** `Duende.BFF.Blazor.Client`

## Server Program.cs

```csharp
using Duende.Bff;
using Duende.Bff.Blazor;

var builder = WebApplication.CreateBuilder(args);
var oidc = builder.Configuration.GetSection("Oidc");

builder.Services.AddRazorComponents()
    .AddInteractiveServerComponents()
    .AddInteractiveWebAssemblyComponents();

builder.Services.AddBff()
    .ConfigureOpenIdConnect(o =>
    {
        o.Authority = oidc["Authority"];
        o.ClientId = oidc["ClientId"];
        o.ClientSecret = oidc["ClientSecret"];
        o.ResponseType = "code";
        o.ResponseMode = "query";
        o.SaveTokens = true;
        o.GetClaimsFromUserInfoEndpoint = true;
        o.MapInboundClaims = false;
        o.Scope.Clear();
        o.Scope.Add("openid");
        o.Scope.Add("profile");
        o.Scope.Add("offline_access");
    })
    .ConfigureCookies(c =>
    {
        c.Cookie.Name = "__Host-blazor";
        c.Cookie.SameSite = SameSiteMode.Strict;
    })
    .AddServerSideSessions()   // recommended for Blazor
    .AddBlazorServer();        // server-side Blazor auth state

builder.Services.AddCascadingAuthenticationState();
builder.Services.AddAuthorization();

var app = builder.Build();

app.UseHttpsRedirection();
app.UseStaticFiles();
app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();
app.UseAntiforgery();

app.MapGet("/api/weather", () => Enumerable.Range(1, 5).Select(i => new
    {
        Date = DateOnly.FromDateTime(DateTime.Now.AddDays(i)),
        TemperatureC = Random.Shared.Next(-20, 55)
    }))
    .RequireAuthorization()
    .AsBffApiEndpoint();

app.MapRazorComponents<App>()
    .AddInteractiveServerRenderMode()
    .AddInteractiveWebAssemblyRenderMode()
    .AddAdditionalAssemblies(typeof(Client._Imports).Assembly);

app.Run();
```

## Client (WASM) Program.cs

```csharp
using Duende.Bff.Blazor.Client;
using Microsoft.AspNetCore.Components.WebAssembly.Hosting;

var builder = WebAssemblyHostBuilder.CreateDefault(args);

builder.Services
    .AddBffBlazorClient(options =>
    {
        // how often the client polls /bff/user to check the session
        options.WebAssemblyStateProviderPollingInterval = 30_000; // 30 seconds (milliseconds)
        options.WebAssemblyStateProviderPollingDelay = 2_000;
    })
    .AddLocalApiHttpClient<WeatherClient>();  // typed client; sends X-CSRF and cookies to the BFF host

builder.Services.AddCascadingAuthenticationState();
builder.Services.AddAuthorizationCore();

await builder.Build().RunAsync();

public class WeatherClient(HttpClient http)
{
    public Task<WeatherForecast[]?> GetAsync() =>
        http.GetFromJsonAsync<WeatherForecast[]>("api/weather");
}

public record WeatherForecast(DateOnly Date, int TemperatureC);
```

## Notes
- `AddBffBlazorClient` registers an `AuthenticationStateProvider`. It reads the user from `/bff/user`, using the state that was persisted during prerendering, and then polls on the interval you set.
- `AddLocalApiHttpClient<T>` points the client's `BaseAddress` at the host and adds the `X-CSRF: 1` header automatically.
- For remote APIs, use `AddRemoteApiHttpClient<T>("remote")`.
