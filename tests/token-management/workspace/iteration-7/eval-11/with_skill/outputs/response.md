# Per-tenant token requests with `ITokenRequestCustomizer` (v4)

`ITokenRequestCustomizer` runs for every outgoing HTTP request. It lets you change the token request parameters, such as `Resource` and `Scope`, based on the request. Because each resource and scope combination has its own cache key, every tenant gets a separately cached token.

## Customizer

```csharp
using Duende.AccessTokenManagement;

public interface ITenantResolver
{
    Task<string> GetTenantIdAsync(HttpRequestMessage request, CancellationToken ct);
}
public interface ITenantConfigStore
{
    Task<TenantApiConfig> GetConfigurationAsync(string tenantId, CancellationToken ct);
}
public sealed record TenantApiConfig(string ApiResource, string RequiredScopes);

public sealed class TenantTokenRequestCustomizer(
    ITenantResolver tenantResolver,
    ITenantConfigStore tenantConfigStore) : ITokenRequestCustomizer
{
    public async Task<TokenRequestParameters> Customize(
        HttpRequestMessage httpRequest,
        TokenRequestParameters baseParameters,
        CancellationToken cancellationToken)
    {
        var tenantId = await tenantResolver.GetTenantIdAsync(httpRequest, cancellationToken);
        var cfg = await tenantConfigStore.GetConfigurationAsync(tenantId, cancellationToken);

        // ✅ Return a copy made with `with`. Don't mutate baseParameters.
        return baseParameters with
        {
            Resource = Resource.Parse(cfg.ApiResource),
            Scope = Scope.Parse(cfg.RequiredScopes),
        };
    }
}
```

The tenant can come from a header, the request URI or an `HttpRequestMessage.Options` value you set before sending.

## Registration

A plain `services.AddSingleton<ITokenRequestCustomizer, ...>()` is **not** picked up. Pass the customizer to the handler. Use the factory overload so it can resolve DI services:

```csharp
builder.Services.AddSingleton<ITenantResolver, HeaderTenantResolver>();
builder.Services.AddSingleton<ITenantConfigStore, TenantConfigStore>();
builder.Services.AddSingleton<TenantTokenRequestCustomizer>();

// User tokens (the logged-in user calling the tenant API)
builder.Services.AddHttpClient("tenant-api-user")
    .AddUserAccessTokenHandler(sp => sp.GetRequiredService<TenantTokenRequestCustomizer>());

// Client credentials (machine to machine)
builder.Services.AddClientCredentialsTokenManagement()
    .AddClient(ClientCredentialsClientName.Parse("tenant.client"), c =>
    {
        c.TokenEndpoint = new Uri("https://sts.example.com/connect/token");
        c.ClientId = ClientId.Parse("saas-app");
        c.ClientSecret = ClientSecret.Parse("...");
    });

builder.Services.AddHttpClient("tenant-api-m2m")
    .AddDefaultAccessTokenResiliency()
    .AddClientCredentialsTokenHandler(
        sp => sp.GetRequiredService<TenantTokenRequestCustomizer>(),
        ClientCredentialsClientName.Parse("tenant.client"));
```

You can also pass an instance: `.AddClientCredentialsTokenHandler(customizer, ClientCredentialsClientName.Parse("tenant.client"))` or `.AddUserAccessTokenHandler(customizer)`.

## Usage

```csharp
app.MapGet("/call-api", async (IHttpClientFactory f, CancellationToken ct) =>
{
    var client = f.CreateClient("tenant-api-user");
    var req = new HttpRequestMessage(HttpMethod.Get, "https://tenant-a.api.example.com/data");
    req.Headers.Add("X-Tenant", "tenant-a");
    var resp = await client.SendAsync(req, ct);
    return Results.Ok(await resp.Content.ReadAsStringAsync(ct));
}).RequireAuthorization();
```

## Caveats
- **Resource indicators with user tokens:** requesting different resources with the same refresh token only works with *reusable* refresh tokens (IdentityServer's default `RefreshTokenUsage.ReUse`). One-time-use rotating refresh tokens aren't supported in that setup.
- **Distributed concurrency control (v4.3+):** if you use a distributed `IUserTokenRequestConcurrencyControl`, override the `ExecuteWithConcurrencyControlAsync(key, UserTokenRequestParameters, ...)` overload. Build the lock key from a hash of the refresh token, DPoP key, resource, scope and the other parameters.
- **Full control:** if you need complete control over how tokens are retrieved, implement `AccessTokenRequestHandler.ITokenRetriever` instead.
