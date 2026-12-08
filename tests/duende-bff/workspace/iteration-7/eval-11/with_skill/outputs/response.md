# Blazor WASM + BFF

## Server project `Program.cs`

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
        options.Scope.Add("api1");
        options.Scope.Add("offline_access");
    })
    .AddBffBlazorClient();   // (Duende.BFF.Blazor) server-side support for WASM clients

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();
app.UseAntiforgery();

// local API used by WeatherClient
app.MapGet("/api/weather", () => Results.Ok(new[] { new { Date = DateTime.Today, TempC = 21 } }))
    .RequireAuthorization()
    .AsBffApiEndpoint();

app.MapRazorComponents<App>()
    .AddInteractiveWebAssemblyRenderMode()
    .AddAdditionalAssemblies(typeof(Client._Imports).Assembly);

app.Run();
```

## Client (WASM) `Program.cs`

```csharp
using Duende.Bff.Blazor.Client;
using Microsoft.AspNetCore.Components.WebAssembly.Hosting;

var builder = WebAssemblyHostBuilder.CreateDefault(args);

builder.Services.AddBffBlazorClient(options =>
{
    options.WebAssemblyStateProviderPollingInterval = 30000; // ms = 30 seconds (default 5000)
});

// typed HttpClient that calls local APIs on the BFF host (adds X-CSRF, sends cookie)
builder.Services.AddLocalApiHttpClient<WeatherClient>();

await builder.Build().RunAsync();

public class WeatherClient(HttpClient client)
{
    public Task<WeatherForecast[]?> GetAsync() =>
        client.GetFromJsonAsync<WeatherForecast[]>("api/weather");
}
```

Packages: `Duende.BFF.Blazor` (server) and `Duende.BFF.Blazor.Client` (WASM). The polling interval controls how often `/bff/user` is polled to detect session expiry; `WebAssemblyStateProviderPollingDelay` (default 1000 ms) sets the initial delay. For remote APIs use `RemoteApiPath` + `AddRemoteApiHttpClient<T>()`.
