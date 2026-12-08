# Migrating to Duende.AccessTokenManagement v4

## Registration

```csharp
using Duende.AccessTokenManagement;

// v4 caches tokens in HybridCache (in-memory L1 by default). Remove AddDistributedMemoryCache().
// For multi-instance deployments, register Redis (AddStackExchangeRedisCache); HybridCache uses it as L2.
services.AddClientCredentialsTokenManagement()
    .AddClient(ClientCredentialsClientName.Parse("api-client"), client =>
    {
        client.TokenEndpoint = new Uri("https://sts.example.com/connect/token"); // string becomes Uri
        client.ClientId = ClientId.Parse("my-service");                          // strongly typed
        client.ClientSecret = ClientSecret.Parse("my-secret");
        client.Scope = Scope.Parse("api1");
    });
```

## Preferred: let HttpClientFactory attach the token

```csharp
services.AddClientCredentialsHttpClient(
    "api",
    ClientCredentialsClientName.Parse("api-client"),
    client => client.BaseAddress = new Uri("https://api.example.com/"));
// includes AddDefaultAccessTokenResiliency (retries once on 401)

public class MyService(IHttpClientFactory factory)
{
    public async Task DoWork(CancellationToken ct)
    {
        var client = factory.CreateClient("api");
        var response = await client.GetAsync("data", ct);
    }
}
```

## If you still need to get the token manually

```csharp
public class MyService(
    IClientCredentialsTokenManager tokenManager,   // was IClientCredentialsTokenManagementService
    IHttpClientFactory factory,
    ILogger<MyService> logger)
{
    public async Task DoWork(CancellationToken ct)
    {
        var result = await tokenManager.GetAccessTokenAsync(
            ClientCredentialsClientName.Parse("api-client"), ct: ct);

        if (!result.Succeeded)          // TokenResult<ClientCredentialsToken>
        {
            logger.LogError("Could not obtain access token");
            return;
        }

        var token = result.GetToken();  // was token.Value
        var client = factory.CreateClient();
        client.SetBearerToken(token.AccessToken.ToString());
        // ...
    }
}
```

## Summary of changes

| v3 | v4 |
|---|---|
| `AddDistributedMemoryCache()` required | `HybridCache` built in, so remove it |
| `IClientCredentialsTokenManagementService` | `IClientCredentialsTokenManager` |
| `token.Value` | `result.Succeeded` + `result.GetToken().AccessToken` |
| string client name / options | `ClientCredentialsClientName`, `ClientId`, `ClientSecret`, `Scope` `.Parse(...)`, `Uri` token endpoint |
| manual retry | `AddDefaultAccessTokenResiliency()` (built into `AddClientCredentialsHttpClient`) |

- Don't call `.GetToken()` without checking `Succeeded` first. It throws when the request failed.
- Don't keep the token in a field. Call the manager on every request; it serves from cache.

See the upgrade guide: https://docs.duendesoftware.com/accesstokenmanagement/upgrading/atm-v3-to-v4/
