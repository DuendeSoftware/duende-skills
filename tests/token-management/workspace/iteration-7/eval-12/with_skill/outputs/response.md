# Minimal client credentials setup (v4)

```bash
dotnet add package Duende.AccessTokenManagement
```

```csharp
using Duende.AccessTokenManagement;

var builder = Host.CreateApplicationBuilder(args);

builder.Services.AddClientCredentialsTokenManagement()
    .AddClient(ClientCredentialsClientName.Parse("api.client"), client =>
    {
        client.TokenEndpoint = new Uri("https://sts.example.com/connect/token");
        client.ClientId = ClientId.Parse("worker");
        client.ClientSecret = ClientSecret.Parse("secret");
        client.Scope = Scope.Parse("api");
    });

builder.Services.AddClientCredentialsHttpClient(
    "api",
    ClientCredentialsClientName.Parse("api.client"),
    client => client.BaseAddress = new Uri("https://api.example.com/"));

builder.Services.AddHostedService<Worker>();
builder.Build().Run();
```

In the worker, inject `IHttpClientFactory` and call `CreateClient("api")`. The token is acquired, cached and attached for you.

- v4 caches tokens in `HybridCache`, so you don't need to register a cache (v3 needed `AddDistributedMemoryCache()`).
- `AddClientCredentialsHttpClient` already includes the retry-once-on-401 resiliency handler.
- Don't cache tokens yourself.
