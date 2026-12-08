# Minimal client credentials setup

```csharp
using Duende.AccessTokenManagement;

var builder = Host.CreateApplicationBuilder(args);

builder.Services.AddDistributedMemoryCache();

builder.Services.AddClientCredentialsTokenManagement()
    .AddClient(ClientCredentialsClientName.Parse("api"), client =>
    {
        client.TokenEndpoint = new Uri("https://sts.example.com/connect/token");
        client.ClientId = ClientId.Parse("worker");
        client.ClientSecret = ClientSecret.Parse("secret");
        client.Scope = Scope.Parse("api1");
    });

builder.Services.AddHttpClient("api", c => c.BaseAddress = new Uri("https://api.example.com/"))
    .AddClientCredentialsTokenHandler(ClientCredentialsClientName.Parse("api"));

builder.Services.AddHostedService<Worker>();
builder.Build().Run();
```

In the worker, `factory.CreateClient("api")` — tokens are acquired, cached and renewed automatically.
