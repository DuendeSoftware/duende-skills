# Per-tenant token requests

Options in v4:

**1. Per-request parameters via `UserTokenRequestParameters` / `ClientCredentialsTokenRequestParameters`.** The HTTP handlers accept parameters, so register one client per tenant, or create the parameters dynamically:

```csharp
builder.Services.AddOpenIdConnectAccessTokenManagement();

builder.Services.AddHttpClient("tenant-api")
    .AddHttpMessageHandler(sp => new TenantTokenHandler(
        sp.GetRequiredService<IUserTokenManager>(),
        sp.GetRequiredService<IHttpContextAccessor>(),
        sp.GetRequiredService<ITenantResolver>()));
```

```csharp
public class TenantTokenHandler(IUserTokenManager tokens, IHttpContextAccessor accessor, ITenantResolver tenants)
    : DelegatingHandler
{
    protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
    {
        var tenant = tenants.Resolve(request);
        var result = await tokens.GetAccessTokenAsync(
            accessor.HttpContext!.User,
            new UserTokenRequestParameters
            {
                Resource = Resource.Parse(tenant.ApiResource),
                Scope = Scope.Parse(tenant.Scopes),
            }, ct);

        if (!result.WasSuccessful(out var token, out _))
            return new HttpResponseMessage(System.Net.HttpStatusCode.Unauthorized);

        request.Headers.Authorization = new("Bearer", token.AccessToken.ToString());
        return await base.SendAsync(request, ct);
    }
}
```

**2. Customize at the extension point.** Implement your own `AccessTokenRequestHandler` subclass / custom token retriever (`AccessTokenRequestHandler.ITokenRetriever`) and plug it with `AddHttpMessageHandler`, or for client credentials register clients per tenant at startup:

```csharp
var ccBuilder = builder.Services.AddClientCredentialsTokenManagement();
foreach (var t in tenantConfig)
    ccBuilder.AddClient(ClientCredentialsClientName.Parse($"tenant-{t.Id}"), c =>
    {
        c.TokenEndpoint = new Uri(t.TokenEndpoint);
        c.ClientId = ClientId.Parse(t.ClientId);
        c.ClientSecret = ClientSecret.Parse(t.Secret);
        c.Scope = Scope.Parse(t.Scopes);
        c.Resource = Resource.Parse(t.ApiResource);
    });
```

Notes: the cache key includes scope and resource, so tokens for different tenants don't collide. Your refresh token must be allowed to request those resources (resource indicators, RFC 8707), and the STS must allow the scopes.
