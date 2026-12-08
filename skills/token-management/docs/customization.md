## Patterns 11-12: Token Request Customization & Custom Retrieval

These patterns provide advanced extensibility for `Duende.AccessTokenManagement` v4. They extend the core `token-management` skill.

## Pattern 11: Custom Token Request Customization

Use `ITokenRequestCustomizer` (v4) to dynamically modify token request parameters per outgoing HTTP request — useful for multi-tenant scenarios where different tenants require different API resources or scopes.

```csharp
public class TenantTokenRequestCustomizer : ITokenRequestCustomizer
{
    private readonly ITenantResolver _tenantResolver;
    private readonly ITenantConfigStore _tenantConfigStore;

    public TenantTokenRequestCustomizer(
        ITenantResolver tenantResolver,
        ITenantConfigStore tenantConfigStore)
    {
        _tenantResolver = tenantResolver;
        _tenantConfigStore = tenantConfigStore;
    }

    public async Task<TokenRequestParameters> Customize(
        HttpRequestMessage httpRequest,
        TokenRequestParameters baseParameters,
        CancellationToken cancellationToken)
    {
        var tenantId = await _tenantResolver.GetTenantIdAsync(httpRequest, cancellationToken);
        var tenantConfig = await _tenantConfigStore.GetConfigurationAsync(tenantId, cancellationToken);

        // ✅ Use 'with' expression to create a modified copy — do not mutate baseParameters
        return baseParameters with
        {
            Resource = Resource.Parse(tenantConfig.ApiResource),
            Scope = Scope.Parse(tenantConfig.RequiredScopes),
        };
    }
}
```

### Registration

Pass the customizer instance to the `Add*Handler` registration methods:

```csharp
var customizer = new TenantTokenRequestCustomizer(tenantResolver, tenantConfigStore);

// ✅ Client credentials client with customizer
services.AddHttpClient("client-credentials-http-client")
    .AddClientCredentialsTokenHandler(customizer,
        ClientCredentialsClientName.Parse("api-client"));

// ✅ User access token client with customizer
services.AddHttpClient("user-access-http-client")
    .AddUserAccessTokenHandler(customizer);
```

---

## Pattern 12: Custom Token Retrieval

Implement `AccessTokenRequestHandler.ITokenRetriever` to completely replace the default token retrieval logic — for example, to combine custom selection logic with the standard token manager:

```csharp
public class CustomTokenRetriever(
    IClientCredentialsTokenManager clientCredentialsTokenManager,
    ClientCredentialsClientName clientName) : AccessTokenRequestHandler.ITokenRetriever
{
    public async Task<TokenResult<AccessTokenRequestHandler.IToken>> GetTokenAsync(
        HttpRequestMessage request, CancellationToken ct)
    {
        var param = new TokenRequestParameters
        {
            ForceTokenRenewal = request.GetForceRenewal() // for retry policies
        };

        var result = await clientCredentialsTokenManager
            .GetAccessTokenAsync(clientName, param, ct);

        if (!result.Succeeded)
        {
            return result.FailedResult;
        }

        return TokenResult.Success(result.Token);
    }
}
```

### Registration via `AddHttpMessageHandler`

```csharp
services.AddHttpClient<ApiClient>()
    .AddDefaultAccessTokenResiliency()
    .AddHttpMessageHandler(provider =>
    {
        var retriever = new CustomTokenRetriever(
            provider.GetRequiredService<IClientCredentialsTokenManager>(),
            ClientCredentialsClientName.Parse("api-client"));
        var logger = provider.GetRequiredService<ILogger<AccessTokenRequestHandler>>();
        var dPoPProofService = provider.GetRequiredService<IDPoPProofService>();
        var dPoPNonceStore = provider.GetRequiredService<IDPoPNonceStore>();

        return new AccessTokenRequestHandler(
            tokenRetriever: retriever,
            dPoPNonceStore: dPoPNonceStore,
            dPoPProofService: dPoPProofService,
            logger: logger);
    });
```

## Concurrency Control With Token Request Parameters (v4.3+)

`IUserTokenRequestConcurrencyControl` has an overload `ExecuteWithConcurrencyControlAsync(UserRefreshToken key, UserTokenRequestParameters parameters, Func<Task<TokenResult<UserToken>>> tokenRetriever, CancellationToken ct)`. It is a default interface method (calls the original overload and ignores parameters), so existing implementations keep compiling, but they can't distinguish requests for different `Resource`/`Scope`. Since v4.3 Duende.AccessTokenManagement calls the overload with parameters, and the default implementation only lets concurrent requests share a refresh when refresh token, DPoP key, resource, scope, challenge scheme, sign-in scheme, caller-supplied client assertion and additional parameters all match.

For a distributed lock implementation, override the parameters overload and build the lock key from a hash of ALL of those values (length-prefix each value, SHA-256, e.g. `token-refresh:{hash}`), not just the refresh token and not `string.GetHashCode()` (not stable across servers).

> ⚠️ Requests with different parameters hit the token endpoint concurrently with the same refresh token. This works with reusable refresh tokens (IdentityServer default `RefreshTokenUsage.ReUse`), but combining resource isolation with one-time-use rotating refresh tokens is not supported.

## Per-Client Cache Settings and Token Length Limits (v4.3+)

- `ConfigureClientCache("client-name", cache => { ... })` (or `services.Configure<ClientCredentialsClientCacheOptions>("client-name", config)`) overrides `UseCacheAutoTuning`, `DefaultCacheLifetime`, `CacheLifetimeBuffer` (seconds) and `LocalCacheExpiration` for one client; `null` properties fall back to the global `ClientCredentialsTokenManagementOptions`. For `LocalCacheExpiration`, `null` means "use the global value".
- `MaxAccessTokenLength` (client credentials and user options; default `AccessToken.MaxLength` = 32768), `MaxIdentityTokenLength` (32768) and `MaxRefreshTokenLength` (4096) raise the token size limits (user token options). A token over the limit throws `InvalidOperationException` naming the option; values must be > 0. In custom `IUserTokenStore` implementations, pass the same limit to `AccessToken.Parse(value, maxLength)` / `RefreshToken.Parse(value, maxLength)`. Larger tokens enlarge the auth cookie; consider a server-side `TicketStore`.

### Related Resources

- [Advanced: Extensibility](https://docs.duendesoftware.com/accesstokenmanagement/advanced/extensibility/)
