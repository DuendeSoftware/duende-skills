# Global auto-tuning, per-client override

Set the global option on `ClientCredentialsTokenManagementOptions`, and override on the specific client (`ClientCredentialsClient`) if your version exposes per-client settings:

```csharp
using Duende.AccessTokenManagement;

builder.Services.AddClientCredentialsTokenManagement(options =>
    {
        options.UseCacheAutoTuning = true; // global
    })
    .AddClient(ClientCredentialsClientName.Parse("internal-api"), c =>
    {
        c.TokenEndpoint = new Uri("https://sts-a.example.com/connect/token");
        c.ClientId = ClientId.Parse("svc");
        c.ClientSecret = ClientSecret.Parse("secret-a");
        c.Scope = Scope.Parse("internal");
    })
    .AddClient(ClientCredentialsClientName.Parse("partner-api"), c =>
    {
        c.TokenEndpoint = new Uri("https://sts-partner.example.com/connect/token");
        c.ClientId = ClientId.Parse("svc-partner");
        c.ClientSecret = ClientSecret.Parse("secret-b");
        c.Scope = Scope.Parse("partner");

        c.UseCacheAutoTuning = false;                       // per-client override
        c.DefaultCacheLifetime = TimeSpan.FromMinutes(2);   // fixed 2 minute lifetime
    });
```

If per-client properties aren't available in your version, implement a custom `IClientCredentialsTokenCache` (or decorate the default) that checks the client name and applies a 2-minute expiration for `partner-api`. Since the two clients use different authorization servers, they already have separate cache keys.
