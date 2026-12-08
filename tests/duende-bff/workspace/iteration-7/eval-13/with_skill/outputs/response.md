# Custom access token retriever in BFF v4

## What changed
In v3 you subclassed `DefaultAccessTokenRetriever` and overrode `GetAccessToken`. In v4 **`DefaultAccessTokenRetriever` is internal**, so you can't inherit from it anymore. Implement **`IAccessTokenRetriever`** directly instead. The context and result types changed too:
- Input: `GetAccessTokenContext`, which exposes the `HttpContext`, the endpoint metadata, the `UserToken`, the `ApiAddress` / local path, and related values.
- Output: an `AccessTokenResult` subtype, such as `BearerTokenResult`, `DPoPTokenResult`, `NoAccessTokenResult` or `AccessTokenRetrievalError`.
- Registration: per endpoint with `.WithAccessTokenRetriever<T>()`.

## Implementation

```csharp
using Duende.AccessTokenManagement.OpenIdConnect;
using Duende.Bff.AccessTokenManagement;

public class HeaderBasedTokenRetriever(
    IUserTokenManager userTokenManager) : IAccessTokenRetriever
{
    public async Task<AccessTokenResult> GetAccessToken(GetAccessTokenContext context)
    {
        var http = context.HttpContext;
        var audience = http.Request.Headers["X-Token-Audience"].ToString();

        if (string.IsNullOrEmpty(audience))
        {
            // default: the user's token BFF already resolved
            return new BearerTokenResult(context.UserToken, "Bearer");
        }

        // Pick a different token, e.g. a resource-specific user token
        var token = await userTokenManager.GetAccessTokenAsync(
            http.User,
            new UserTokenRequestParameters { Resource = $"urn:{audience}" },
            http.RequestAborted);

        if (!token.Succeeded)
        {
            return new AccessTokenRetrievalError
            {
                Error = "token_error",
                ErrorDescription = "Could not obtain token for " + audience
            };
        }

        return new BearerTokenResult(token.Token.AccessToken, "Bearer");
    }
}
```

The exact token-manager signatures depend on your Duende.AccessTokenManagement version. The pattern stays the same: read the header from `context.HttpContext`, decide which token to use, and return a `BearerTokenResult`.

Simplest form, matching the docs:

```csharp
public class MyTokenRetriever : IAccessTokenRetriever
{
    public Task<AccessTokenResult> GetAccessToken(GetAccessTokenContext context)
        => Task.FromResult<AccessTokenResult>(new BearerTokenResult(context.UserToken, "Bearer"));
}
```

## Registration

```csharp
builder.Services.AddBff()
    .ConfigureOpenIdConnect(/* ... SaveTokens = true, offline_access ... */)
    .AddRemoteApis();

builder.Services.AddTransient<HeaderBasedTokenRetriever>();

app.MapRemoteBffApiEndpoint("/api/custom", new Uri("https://api.example.com"))
    .WithAccessToken(RequiredTokenType.User)
    .WithAccessTokenRetriever<HeaderBasedTokenRetriever>();
```

## Notes
- Any token-selection header the browser sends can be tampered with. Only select among tokens the user is already entitled to, and never take a token from the header itself.
- If you used `TokenType.OptionalUserToken` in v3, it's now `RequiredTokenType.UserOrNone`. `.RequireAccessToken(TokenType.X)` is now `.WithAccessToken(RequiredTokenType.X)`.
