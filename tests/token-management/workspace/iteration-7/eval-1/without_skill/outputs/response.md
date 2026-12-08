# Client credentials for a worker service

Note: your project uses `Microsoft.NET.Sdk.Web`; for a pure worker you can switch to `Microsoft.NET.Sdk.Worker`, but the code below works either way.

```csharp
using Duende.AccessTokenManagement;

var builder = Host.CreateApplicationBuilder(args);

builder.Services.AddDistributedMemoryCache(); // HybridCache/IDistributedCache backing; use Redis in multi-instance

builder.Services.AddClientCredentialsTokenManagement()
    .AddClient(ClientCredentialsClientName.Parse("catalog.client"), client =>
    {
        client.TokenEndpoint = new Uri("https://sts.example.com/connect/token");
        client.ClientId = ClientId.Parse("catalog-worker");
        client.ClientSecret = ClientSecret.Parse("worker-secret");
        client.Scope = Scope.Parse("catalog:read");
    });

builder.Services.AddHttpClient("catalog", c =>
    {
        c.BaseAddress = new Uri(builder.Configuration["Apis:CatalogApi"]!); // https://api.example.com/catalog/
    })
    .AddClientCredentialsTokenHandler(ClientCredentialsClientName.Parse("catalog.client"));

builder.Services.AddHostedService<CatalogWorker>();

builder.Build().Run();

public class CatalogWorker(IHttpClientFactory factory, ILogger<CatalogWorker> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested)
        {
            var client = factory.CreateClient("catalog");
            var response = await client.GetAsync("items", ct);
            logger.LogInformation("Catalog returned {Status}", response.StatusCode);
            await Task.Delay(TimeSpan.FromMinutes(1), ct);
        }
    }
}
```

The handler requests, caches and renews the token automatically; don't store the secret in code in production — load it from configuration/secret store.
