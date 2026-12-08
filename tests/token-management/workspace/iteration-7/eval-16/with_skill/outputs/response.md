# Global `UseCacheAutoTuning`, overridden for one client (v4.3+)

```csharp
using Duende.AccessTokenManagement;

builder.Services.AddClientCredentialsTokenManagement(options =>
    {
        options.UseCacheAutoTuning = true;   // global (default is false)
    })
    .AddClient(ClientCredentialsClientName.Parse("internal-api"), c =>
    {
        c.TokenEndpoint = new Uri("https://sts-a.example.com/connect/token");
        c.ClientId = ClientId.Parse("svc");
        c.ClientSecret = ClientSecret.Parse("...");
        c.Scope = Scope.Parse("internal");
    })
    .AddClient(ClientCredentialsClientName.Parse("partner-api"), c =>
    {
        c.TokenEndpoint = new Uri("https://sts-partner.example.com/oauth/token");
        c.ClientId = ClientId.Parse("svc-partner");
        c.ClientSecret = ClientSecret.Parse("...");
        c.Scope = Scope.Parse("partner");
    })
    .ConfigureClientCache("partner-api", cache =>
    {
        cache.UseCacheAutoTuning = false;
        cache.DefaultCacheLifetime = TimeSpan.FromMinutes(2);
    });
```

You can do the same thing with the options API:

```csharp
builder.Services.Configure<ClientCredentialsClientCacheOptions>("partner-api", cache =>
{
    cache.UseCacheAutoTuning = false;
    cache.DefaultCacheLifetime = TimeSpan.FromMinutes(2);
});
```

How it works:
- `ClientCredentialsClientCacheOptions` properties (`UseCacheAutoTuning`, `DefaultCacheLifetime`, `CacheLifetimeBuffer` in seconds, `LocalCacheExpiration`) are nullable.
- Any property you leave `null` falls back to the global `ClientCredentialsTokenManagementOptions`.
- `internal-api` keeps auto-tuning. `partner-api` is cached for a fixed 2 minutes (minus the buffer).
- This needs Duende.AccessTokenManagement **4.3 or later**, so update the package if you're on 4.0.
