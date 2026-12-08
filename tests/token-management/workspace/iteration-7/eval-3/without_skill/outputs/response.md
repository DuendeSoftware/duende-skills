# Migrating to Duende.AccessTokenManagement v4

Main v4 changes:
- Strongly typed values: `ClientCredentialsClientName`, `ClientId`, `ClientSecret`, `Scope`, and `TokenEndpoint` is a `Uri`.
- Caching uses `HybridCache` (still backed by `IDistributedCache` if registered).
- `IClientCredentialsTokenManagementService` was replaced by `IClientCredentialsTokenManager`, and results are returned as a `TokenResult<T>` instead of throwing / null.

```csharp
using Duende.AccessTokenManagement;

services.AddDistributedMemoryCache(); // optional L2; HybridCache is used internally

services.AddClientCredentialsTokenManagement()
    .AddClient(ClientCredentialsClientName.Parse("api-client"), client =>
    {
        client.TokenEndpoint = new Uri("https://sts.example.com/connect/token");
        client.ClientId = ClientId.Parse("my-service");
        client.ClientSecret = ClientSecret.Parse("my-secret");
        client.Scope = Scope.Parse("api1");
    });

// Preferred: let HttpClientFactory attach tokens
services.AddHttpClient<MyService>(c => c.BaseAddress = new Uri("https://api.example.com/"))
    .AddClientCredentialsTokenHandler(ClientCredentialsClientName.Parse("api-client"));
```

Manual retrieval if you still need it:

```csharp
public class MyService(IClientCredentialsTokenManager tokenManager, HttpClient client)
{
    private static readonly ClientCredentialsClientName ClientName =
        ClientCredentialsClientName.Parse("api-client");

    public async Task DoWork(CancellationToken ct)
    {
        var result = await tokenManager.GetAccessTokenAsync(ClientName, ct: ct);
        if (!result.WasSuccessful(out var token, out var failure))
        {
            throw new InvalidOperationException($"Token request failed: {failure.Error}");
        }

        client.SetBearerToken(token.AccessToken.ToString());
        // ... call API
    }
}
```

Prefer the handler approach; it also handles DPoP and 401 retry. Don't cache the token yourself — the library caches it.
