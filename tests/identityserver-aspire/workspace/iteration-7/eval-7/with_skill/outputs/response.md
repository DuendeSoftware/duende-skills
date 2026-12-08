# Aspire integration test fixture with IdentityServer

Test project references `Aspire.Hosting.Testing`, xUnit, and the AppHost project.

```csharp
using Aspire.Hosting;
using Aspire.Hosting.Testing;
using Xunit;

public sealed class IdentityAspireFixture : IAsyncLifetime
{
    private DistributedApplication? _app;

    public async Task InitializeAsync()
    {
        var builder = await DistributedApplicationTestingBuilder
            .CreateAsync<Projects.MyApp_AppHost>();

        builder.Services.ConfigureHttpClientDefaults(http =>
            http.AddStandardResilienceHandler());

        _app = await builder.BuildAsync();

        using var cts = new CancellationTokenSource(TimeSpan.FromMinutes(3));
        await _app.StartAsync(cts.Token);

        // Name must match AddProject<...>("identity-server") in the AppHost
        await _app.ResourceNotifications
            .WaitForResourceHealthyAsync("identity-server", cts.Token);
        await _app.ResourceNotifications
            .WaitForResourceHealthyAsync("weather-api", cts.Token);
    }

    /// Dynamic https://localhost:{port} of IdentityServer.
    public Uri GetAuthorityUrl() =>
        _app!.GetEndpoint("identity-server", "https");

    /// HttpClient with the weather API's dynamic base address.
    public HttpClient CreateApiClient() =>
        _app!.CreateHttpClient("weather-api");

    public HttpClient CreateIdentityServerClient() =>
        _app!.CreateHttpClient("identity-server", "https");

    public async Task DisposeAsync()
    {
        if (_app is not null)
        {
            await _app.StopAsync();
            await _app.DisposeAsync();
        }
    }
}

[CollectionDefinition("aspire")]
public class AspireCollection : ICollectionFixture<IdentityAspireFixture>;
```

## Example tests

```csharp
[Collection("aspire")]
public class WeatherApiTests(IdentityAspireFixture fx)
{
    [Fact]
    public async Task Discovery_document_is_available()
    {
        using var http = new HttpClient();
        var disco = await http.GetDiscoveryDocumentAsync(fx.GetAuthorityUrl().ToString()); // Duende.IdentityModel
        Assert.False(disco.IsError, disco.Error);
    }

    [Fact]
    public async Task Api_rejects_anonymous()
    {
        var api = fx.CreateApiClient();
        var res = await api.GetAsync("/weatherforecast");
        Assert.Equal(HttpStatusCode.Unauthorized, res.StatusCode);
    }

    [Fact]
    public async Task Api_accepts_client_credentials_token()
    {
        using var http = new HttpClient();
        var disco = await http.GetDiscoveryDocumentAsync(fx.GetAuthorityUrl().ToString());
        var token = await http.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
        {
            Address = disco.TokenEndpoint,
            ClientId = "test-client",
            ClientSecret = "secret",
            Scope = "weather.read"
        });
        Assert.False(token.IsError, token.Error);

        var api = fx.CreateApiClient();
        api.SetBearerToken(token.AccessToken!);
        var res = await api.GetAsync("/weatherforecast");
        res.EnsureSuccessStatusCode();
    }
}
```

Key points:
- `WaitForResourceHealthyAsync("identity-server")` ensures IdentityServer (with its `/health` endpoint) is ready before tests run — requires health checks registered in IdentityServer.
- The authority uses a dynamic port; always get it via `GetEndpoint("identity-server", "https")`, never hardcode.
- `CreateHttpClient("weather-api")` gives a pre-addressed client.
- Use a collection fixture so the AppHost starts once per test run.
