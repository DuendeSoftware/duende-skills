# Custom access token retriever in BFF v4

## What changed
- **v3:** `IAccessTokenRetriever` had a `DefaultAccessTokenRetriever` class you could inherit from and override. Its `GetAccessToken(AccessTokenRetrievalContext)` method returned an `AccessTokenResult`.
- **v4:** the default implementation is now internal/sealed, so you can't subclass it anymore. You implement `IAccessTokenRetriever` directly. The token comes back as a result type: `BearerTokenResult`, `DPoPTokenResult`, `NoAccessTokenResult`, or `AccessTokenRetrievalError`. The context gives you the `HttpContext`, the endpoint metadata (required token type, user token parameters), the local path and the API address.
- **Defaults:** you get the default behavior by resolving tokens yourself through `HttpContext.GetUserAccessTokenAsync` / `GetClientAccessTokenAsync` (from Duende.AccessTokenManagement), using composition instead of inheritance.

## v4 implementation

```csharp
using Duende.Bff.AccessTokenManagement;
using Duende.AccessTokenManagement.OpenIdConnect;

public sealed class HeaderBasedTokenRetriever : IAccessTokenRetriever
{
    public async Task<AccessTokenResult> GetAccessTokenAsync(
        AccessTokenRetrievalContext context, CancellationToken ct = default)
    {
        var http = context.HttpContext;
        var mode = http.Request.Headers["X-Token-Type"].ToString();

        if (mode.Equals("client", StringComparison.OrdinalIgnoreCase))
        {
            var client = await http.GetClientAccessTokenAsync(ct: ct);
            return ToResult(client);
        }

        // default: the user token, optionally with a specific resource/scope
        var parameters = new UserTokenRequestParameters
        {
            Resource = mode == "reports" ? Resource.Parse("urn:reports") : null
        };
        var user = await http.GetUserAccessTokenAsync(parameters, ct);
        return ToResult(user);
    }

    private static AccessTokenResult ToResult(TokenResult<UserToken> r) =>
        r.WasSuccessful(out var token, out var failure)
            ? new BearerTokenResult { AccessToken = token.AccessToken }
            : new AccessTokenRetrievalError { Error = failure.Error };

    private static AccessTokenResult ToResult(TokenResult<ClientCredentialsToken> r) =>
        r.WasSuccessful(out var token, out var failure)
            ? new BearerTokenResult { AccessToken = token.AccessToken }
            : new AccessTokenRetrievalError { Error = failure.Error };
}
```

## Registration

```csharp
builder.Services.AddTransient<HeaderBasedTokenRetriever>();

app.MapRemoteBffApiEndpoint("/api/data", new Uri("https://api.example.com"))
   .WithAccessToken(RequiredTokenType.UserOrClient)
   .WithAccessTokenRetriever<HeaderBasedTokenRetriever>();
```

For YARP routes, set the retriever through route metadata in the same way, using `WithAccessTokenRetriever<T>()` on the `RouteConfig`.

## Migration notes
1. Rename the method you implement to the async v4 signature, which takes a `CancellationToken`.
2. Replace `.RequireAccessToken(TokenType.X)` with `.WithAccessToken(RequiredTokenType.X)`.
3. Return the new result types. Exact type names can vary slightly between 4.x minor versions, so check IntelliSense.
