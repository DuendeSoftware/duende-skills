# Client credentials for a .NET 10 worker with Duende.AccessTokenManagement v4

You only need the `Duende.AccessTokenManagement` package. It's already referenced.

## Program.cs

```csharp
using Duende.AccessTokenManagement;

var builder = Host.CreateApplicationBuilder(args);

// 1. Define the client credentials client (v4 strongly typed values)
builder.Services.AddClientCredentialsTokenManagement()
    .AddClient(ClientCredentialsClientName.Parse("catalog.client"), client =>
    {
        client.TokenEndpoint = new Uri("https://sts.example.com/connect/token");
        client.ClientId = ClientId.Parse("catalog-worker");
        client.ClientSecret = ClientSecret.Parse("worker-secret"); // load from secrets/Key Vault in production
        client.Scope = Scope.Parse("catalog:read");
    });

// 2. Register a named HttpClient that gets, caches, refreshes and attaches the token.
//    AddClientCredentialsHttpClient also adds the resiliency handler (retries once on 401).
builder.Services.AddClientCredentialsHttpClient(
    "catalog",
    ClientCredentialsClientName.Parse("catalog.client"),
    client => client.BaseAddress = new Uri("https://api.example.com/catalog/"));

builder.Services.AddHostedService<CatalogWorker>();

builder.Build().Run();
```

## The worker

```csharp
public sealed class CatalogWorker(IHttpClientFactory httpClientFactory, ILogger<CatalogWorker> logger)
    : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        while (!stoppingToken.IsCancellationRequested)
        {
            // The token is attached automatically. Don't cache tokens yourself.
            var client = httpClientFactory.CreateClient("catalog");
            var response = await client.GetAsync("items", stoppingToken);

            if (response.IsSuccessStatusCode)
            {
                var body = await response.Content.ReadAsStringAsync(stoppingToken);
                logger.LogInformation("Catalog: {Body}", body);
            }
            else
            {
                logger.LogWarning("Catalog API returned {Status}", response.StatusCode);
            }

            await Task.Delay(TimeSpan.FromMinutes(1), stoppingToken);
        }
    }
}
```

## Notes
- In v4, tokens are cached in `HybridCache` (in-memory by default). If you register `AddStackExchangeRedisCache`, it becomes the L2 cache for multi-instance deployments. You don't need `AddDistributedMemoryCache()`.
- If you'd rather use a typed client, call `.AddClientCredentialsTokenHandler(...)` and add `.AddDefaultAccessTokenResiliency()` yourself.
- Never put the secret in source. Use user-secrets, environment variables or Key Vault. Consider `private_key_jwt` (`IClientAssertionService`) for production.
- Your project uses `Microsoft.NET.Sdk.Web`. A plain worker can use `Microsoft.NET.Sdk.Worker` with `Host.CreateApplicationBuilder`. With the Web SDK, `WebApplication.CreateBuilder` works the same way.
