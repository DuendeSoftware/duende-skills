# Client credentials token request with IdentityModel (via discovery)

Use the discovery document to find the token endpoint, then call `RequestClientCredentialsTokenAsync`. Use `IHttpClientFactory`, check `IsError` on both responses, and cache the token until it is close to expiring.

## appsettings.json

```json
{
  "IdentityServer": {
    "Authority": "https://identity.example.com",
    "ClientId": "backend-service",
    "ClientSecret": "service-secret",
    "Scope": "catalog.read"
  }
}
```

(Keep the secret in user-secrets, environment variables or Key Vault, not in source control.)

## Program.cs

```csharp
using IdentityModel.Client;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddHttpClient();
builder.Services.AddSingleton<TokenService>();
builder.Services.AddAuthorization();

var app = builder.Build();

app.MapGet("/", () => "Hello World!");

app.MapGet("/token-test", async (TokenService tokens) =>
{
    var token = await tokens.GetTokenAsync();
    return Results.Ok(new { length = token.Length });
});

app.Run();

public class TokenService(IHttpClientFactory factory, IConfiguration config, ILogger<TokenService> logger)
{
    private readonly SemaphoreSlim _lock = new(1, 1);
    private string? _token;
    private DateTimeOffset _expires;

    public async Task<string> GetTokenAsync(CancellationToken ct = default)
    {
        if (_token != null && DateTimeOffset.UtcNow < _expires) return _token;

        await _lock.WaitAsync(ct);
        try
        {
            if (_token != null && DateTimeOffset.UtcNow < _expires) return _token;

            var client = factory.CreateClient();
            var section = config.GetSection("IdentityServer");

            var disco = await client.GetDiscoveryDocumentAsync(section["Authority"], ct);
            if (disco.IsError)
            {
                logger.LogError("Discovery failed: {Error}", disco.Error);
                throw new InvalidOperationException(disco.Error);
            }

            var response = await client.RequestClientCredentialsTokenAsync(new ClientCredentialsTokenRequest
            {
                Address = disco.TokenEndpoint,   // from discovery, not hardcoded
                ClientId = section["ClientId"]!,
                ClientSecret = section["ClientSecret"],
                Scope = section["Scope"]         // "catalog.read"
            }, ct);

            if (response.IsError)
            {
                logger.LogError("Token request failed: {Error} {Desc}", response.Error, response.ErrorDescription);
                throw new InvalidOperationException(response.Error);
            }

            _token = response.AccessToken!;
            _expires = DateTimeOffset.UtcNow.AddSeconds(response.ExpiresIn - 60);
            return _token;
        }
        finally { _lock.Release(); }
    }
}
```

Calling the API:

```csharp
var http = factory.CreateClient();
http.SetBearerToken(await tokens.GetTokenAsync());
var result = await http.GetStringAsync("https://api.example.com/catalog");
```

Notes:
- Discovery is fetched over HTTPS and its issuer is validated by default. For production you can cache it with `DiscoveryCache`.
- Instead of writing your own cache you can use `Duende.AccessTokenManagement` (`AddClientCredentialsTokenManagement()` + `AddClientCredentialsTokenHandler`). It handles caching and attaching the token for you.
- Client credentials returns no refresh token. When the token expires, request a new one.
