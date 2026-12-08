# Blazor WASM with BFF

Packages: the server project needs `Duende.BFF` and `Duende.BFF.Blazor`. The client project needs `Duende.BFF.Blazor.Client`.

## Server: `Program.cs` (host project)

```csharp
using Duende.Bff;
using Duende.Bff.Blazor;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddRazorComponents()
    .AddInteractiveWebAssemblyComponents();

builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = builder.Configuration["Oidc:Authority"];
        options.ClientId = builder.Configuration["Oidc:ClientId"];
        options.ClientSecret = builder.Configuration["Oidc:ClientSecret"];
        options.ResponseType = "code";
        options.ResponseMode = "query";
        options.SaveTokens = true;
        options.MapInboundClaims = false;
        options.GetClaimsFromUserInfoEndpoint = true;
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access");
    })
    .ConfigureCookies(o => o.Cookie.SameSite = SameSiteMode.Lax)
    .AddBffBlazorClient();       // auth state provider for prerendering and server-side Blazor

builder.Services.AddCascadingAuthenticationState();
builder.Services.AddAuthorization();

var app = builder.Build();

app.UseWebAssemblyDebugging(); // dev only
app.UseStaticFiles();
app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();
app.UseAntiforgery();

// Local API that WeatherClient calls
app.MapGet("/WeatherForecast", () =>
        Enumerable.Range(1, 5).Select(i => new WeatherForecast(
            DateOnly.FromDateTime(DateTime.Now.AddDays(i)), Random.Shared.Next(-20, 55), "Mild")))
    .RequireAuthorization()
    .AsBffApiEndpoint();

app.MapRazorComponents<App>()
    .AddInteractiveWebAssemblyRenderMode()
    .AddAdditionalAssemblies(typeof(Client._Imports).Assembly);

app.Run();
```

## Client: `Program.cs` (WASM project)

```csharp
using Duende.Bff.Blazor.Client;
using Microsoft.AspNetCore.Components.WebAssembly.Hosting;

var builder = WebAssemblyHostBuilder.CreateDefault(args);

builder.Services.AddBffBlazorClient(options =>
{
    options.Polling = new BffBlazorClientPollingOptions
    {
        Interval = TimeSpan.FromSeconds(30)   // default is 5 seconds
    };
});

builder.Services.AddCascadingAuthenticationState();
builder.Services.AddAuthorizationCore();

// Typed client for local BFF API calls: base address is the host, X-CSRF header added automatically
builder.Services.AddLocalApiHttpClient<WeatherClient>();

await builder.Build().RunAsync();
```

## WeatherClient

```csharp
public class WeatherClient(HttpClient client)
{
    public Task<WeatherForecast[]?> GetForecasts() =>
        client.GetFromJsonAsync<WeatherForecast[]>("WeatherForecast");
}

public record WeatherForecast(DateOnly Date, int TemperatureC, string Summary);
```

## Notes
- The WASM client never sees tokens. It polls `/bff/user` every 30 s to keep its authentication state in sync and notice when the session expires.
- Clients from `AddLocalApiHttpClient<T>` send the `X-CSRF: 1` header that `.AsBffApiEndpoint()` requires.
- For remote APIs proxied by the host, use `AddRemoteApiHttpClient<T>`. Its base path comes from `RemoteApiPath` (default `/api/remote`).
