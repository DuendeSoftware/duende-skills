Using `Aspire.Hosting.Testing` with xUnit:

```xml
<PackageReference Include="Aspire.Hosting.Testing" Version="9.5.0" />
<PackageReference Include="xunit" Version="2.9.*" />
<ProjectReference Include="..\AppHost\AppHost.csproj" />
```

```csharp
using Aspire.Hosting;
using Aspire.Hosting.ApplicationModel;
using Aspire.Hosting.Testing;
using Microsoft.Extensions.DependencyInjection;

public sealed class AspireAppFixture : IAsyncLifetime
{
    private static readonly TimeSpan StartupTimeout = TimeSpan.FromMinutes(3);
    private DistributedApplication? _app;

    public DistributedApplication App => _app ?? throw new InvalidOperationException("Not started");

    public async Task InitializeAsync()
    {
        var appHost = await DistributedApplicationTestingBuilder.CreateAsync<Projects.AppHost>();

        appHost.Services.ConfigureHttpClientDefaults(http =>
            http.AddStandardResilienceHandler());

        _app = await appHost.BuildAsync();

        using var cts = new CancellationTokenSource(StartupTimeout);
        await _app.StartAsync(cts.Token);

        await _app.ResourceNotifications.WaitForResourceHealthyAsync("identityserver", cts.Token);
        await _app.ResourceNotifications.WaitForResourceHealthyAsync("weatherapi", cts.Token);
    }

    public Uri GetAuthorityUrl() => App.GetEndpoint("identityserver", "https");

    public HttpClient CreateWeatherApiClient() => App.CreateHttpClient("weatherapi", "https");

    public HttpClient CreateIdentityServerClient() => App.CreateHttpClient("identityserver", "https");

    public async Task<string> GetAccessTokenAsync(string clientId, string secret, string scope)
    {
        using var client = CreateIdentityServerClient();
        var resp = await client.PostAsync("connect/token", new FormUrlEncodedContent(new Dictionary<string, string>
        {
            ["grant_type"] = "client_credentials",
            ["client_id"] = clientId,
            ["client_secret"] = secret,
            ["scope"] = scope
        }));
        resp.EnsureSuccessStatusCode();
        using var doc = System.Text.Json.JsonDocument.Parse(await resp.Content.ReadAsStringAsync());
        return doc.RootElement.GetProperty("access_token").GetString()!;
    }

    public async Task DisposeAsync()
    {
        if (_app is not null) await _app.DisposeAsync();
    }
}

[CollectionDefinition("Aspire")]
public class AspireCollection : ICollectionFixture<AspireAppFixture>;

[Collection("Aspire")]
public class WeatherApiTests(AspireAppFixture fx)
{
    [Fact]
    public async Task Discovery_document_is_available()
    {
        using var client = fx.CreateIdentityServerClient();
        var resp = await client.GetAsync(".well-known/openid-configuration");
        Assert.True(resp.IsSuccessStatusCode);
    }

    [Fact]
    public async Task Weather_requires_token()
    {
        using var client = fx.CreateWeatherApiClient();
        var resp = await client.GetAsync("weatherforecast");
        Assert.Equal(System.Net.HttpStatusCode.Unauthorized, resp.StatusCode);
    }

    [Fact]
    public async Task Weather_with_token_succeeds()
    {
        var token = await fx.GetAccessTokenAsync("m2m", "secret", "weatherapi");
        using var client = fx.CreateWeatherApiClient();
        client.DefaultRequestHeaders.Authorization = new("Bearer", token);
        var resp = await client.GetAsync("weatherforecast");
        resp.EnsureSuccessStatusCode();
    }
}
```

Notes: a collection fixture starts the AppHost once for all tests; `WaitForResourceHealthyAsync` requires health checks (`MapDefaultEndpoints` / `WithHttpHealthCheck("/health")`) on IdentityServer; the authority used by the API must match the issuer the tests receive tokens from (use the same `https` endpoint).
