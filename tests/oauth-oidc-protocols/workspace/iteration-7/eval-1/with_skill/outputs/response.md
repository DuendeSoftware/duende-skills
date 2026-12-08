# Client Credentials Token Request with IdentityModel (via Discovery)

Client credentials is the machine-to-machine grant: no user, so the access token carries only client claims. Resolve the token endpoint from the discovery document (`/.well-known/openid-configuration`) instead of hardcoding `/connect/token`.

## appsettings.json

```json
{
  "Logging": { "LogLevel": { "Default": "Information", "Microsoft.AspNetCore": "Warning" } },
  "AllowedHosts": "*",
  "IdentityServer": {
    "Authority": "https://identity.example.com"
  },
  "CatalogClient": {
    "ClientId": "backend-service",
    "Scope": "catalog.read"
  }
}
```

Keep `ClientSecret` out of source control (user secrets / Key Vault / env var `CatalogClient__ClientSecret`). For local dev: `dotnet user-secrets set "CatalogClient:ClientSecret" "service-secret"`.

## Program.cs

```csharp
using IdentityModel.Client;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddHttpClient("identity");
builder.Services.AddHttpClient("catalog", c => c.BaseAddress = new Uri("https://api.example.com/"));
builder.Services.AddSingleton<CatalogTokenService>();

builder.Services.AddAuthorization();

var app = builder.Build();

app.MapGet("/", () => "Hello World!");

app.MapGet("/catalog", async (CatalogTokenService tokens, IHttpClientFactory factory) =>
{
    var accessToken = await tokens.GetAccessTokenAsync();

    var client = factory.CreateClient("catalog");
    client.SetBearerToken(accessToken);   // just forward it; never parse the access token

    var response = await client.GetAsync("catalog/items");
    return Results.Content(await response.Content.ReadAsStringAsync(),
        response.Content.Headers.ContentType?.ToString(),
        statusCode: (int)response.StatusCode);
});

app.Run();

public class CatalogTokenService(IHttpClientFactory factory, IConfiguration config)
{
    private readonly SemaphoreSlim _lock = new(1, 1);
    private string? _token;
    private DateTimeOffset _expires;

    public async Task<string> GetAccessTokenAsync(CancellationToken ct = default)
    {
        if (_token is not null && DateTimeOffset.UtcNow < _expires) return _token;

        await _lock.WaitAsync(ct);
        try
        {
            if (_token is not null && DateTimeOffset.UtcNow < _expires) return _token;

            var http = factory.CreateClient("identity");

            // 1. Discovery – resolves the token endpoint (no hardcoded URL)
            var disco = await http.GetDiscoveryDocumentAsync(
                config["IdentityServer:Authority"], ct);
            if (disco.IsError) throw new InvalidOperationException($"Discovery failed: {disco.Error}");

            // 2. Client credentials token request
            var response = await http.RequestClientCredentialsTokenAsync(
                new ClientCredentialsTokenRequest
                {
                    Address = disco.TokenEndpoint,
                    ClientId = config["CatalogClient:ClientId"]!,          // backend-service
                    ClientSecret = config["CatalogClient:ClientSecret"]!,  // service-secret
                    Scope = config["CatalogClient:Scope"]                  // catalog.read
                }, ct);

            if (response.IsError)
                throw new InvalidOperationException($"Token request failed: {response.Error} {response.ErrorDescription}");

            _token = response.AccessToken!;
            // refresh a minute before expiry to avoid using an expired token
            _expires = DateTimeOffset.UtcNow.AddSeconds(response.ExpiresIn - 60);
            return _token;
        }
        finally { _lock.Release(); }
    }
}
```

What goes over the wire:

```
POST /connect/token   (endpoint taken from disco.TokenEndpoint)
Authorization: Basic base64(backend-service:service-secret)
Content-Type: application/x-www-form-urlencoded

grant_type=client_credentials&scope=catalog.read
```

Response: `{ "access_token": "...", "expires_in": 3600, "token_type": "Bearer", "scope": "catalog.read" }`. There's no refresh token. When the token expires, you ask for a new one.

## Notes
- **Cache tokens.** Don't request a new token for each API call. The service above caches until just before expiry. In production, consider **Duende.AccessTokenManagement** (`AddClientCredentialsTokenManagement()` + `.AddClientCredentialsTokenHandler(...)`). It handles caching, discovery and refresh for you.
- **Server side:** the client must be registered with `AllowedGrantTypes = GrantTypes.ClientCredentials`, `ClientSecrets = { new Secret("service-secret".Sha256()) }`, `AllowedScopes = { "catalog.read" }`, and `catalog.read` must exist as an `ApiScope`.
- **If you get `invalid_client`,** check the client ID and secret. If you get `invalid_scope`, the scope is missing from `AllowedScopes` or isn't defined.
- **Package name:** IdentityModel 7 is now published as `Duende.IdentityModel`. The API is the same, but the namespace is `Duende.IdentityModel.Client`.
