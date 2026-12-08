# Custom token retriever in BFF v4

**What changed:** in v4 `DefaultAccessTokenRetriever` is `internal`, so you can no longer inherit from it. Implement `IAccessTokenRetriever` directly. The context (`GetAccessTokenContext`) gives you the `HttpContext`, the endpoint metadata, and the user token already resolved by BFF; you return an `AccessTokenResult` (e.g. `BearerTokenResult`, or a no-token/error result).

```csharp
using Duende.Bff.AccessTokenManagement;

public class HeaderBasedTokenRetriever : IAccessTokenRetriever
{
    public async Task<AccessTokenResult> GetAccessToken(GetAccessTokenContext context)
    {
        var http = context.HttpContext;
        var audience = http.Request.Headers["X-Token-Audience"].ToString();

        if (audience == "partner")
        {
            // e.g. a client-credentials or exchanged token for the partner API
            var partnerToken = await http.RequestServices
                .GetRequiredService<IPartnerTokenService>()
                .GetTokenAsync(http.RequestAborted);
            return new BearerTokenResult(partnerToken, "Bearer");
        }

        // default: the user's access token
        return new BearerTokenResult(context.UserToken, "Bearer");
    }
}
```

Register DI + per endpoint:

```csharp
builder.Services.AddTransient<HeaderBasedTokenRetriever>();

app.MapRemoteBffApiEndpoint("/api/custom", new Uri("https://api.example.com"))
    .WithAccessToken(RequiredTokenType.User)
    .WithAccessTokenRetriever<HeaderBasedTokenRetriever>();

// YARP:
// new RouteConfig { ... }.WithAccessToken(RequiredTokenType.User).WithAccessTokenRetriever<HeaderBasedTokenRetriever>()
```

Migration notes: replace `override GetAccessToken(...)` + `base.GetAccessToken(...)` with your own logic using `context.UserToken`; v3 `TokenType` → `RequiredTokenType`. If the header comes from the browser, validate it (allow-list) — never let the client pick arbitrary tokens.
