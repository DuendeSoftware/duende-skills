# Use `RequiredTokenType.UserOrNone`

`UserOrNone` attaches the user's access token when someone is logged in. For anonymous visitors it forwards the request **without a token and without a challenge**. It replaces v3's `OptionalUserToken`.

| Type | Anonymous behavior |
|---|---|
| `User` | Challenges (401). Not what you want here |
| `UserOrClient` | Falls back to a client-credentials token |
| `None` | Never attaches a token, even for logged-in users |
| **`UserOrNone`** | Token if logged in, nothing if anonymous ✅ |

```csharp
using Duende.Bff;
using Duende.Bff.AccessTokenManagement;
using Duende.Bff.Yarp;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddBff()
    .ConfigureOpenIdConnect(options =>
    {
        options.Authority = "https://idp.example.com";
        options.ClientId = "spa-bff-client";
        options.ClientSecret = "secret";
        options.ResponseType = "code";
        options.ResponseMode = "query";
        options.SaveTokens = true;
        options.MapInboundClaims = false;
        options.Scope.Clear();
        options.Scope.Add("openid");
        options.Scope.Add("profile");
        options.Scope.Add("offline_access");
    })
    .AddRemoteApis();   // package: Duende.BFF.Yarp

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.MapRemoteBffApiEndpoint("/api/reports", new Uri("https://reports-api.example.com/reports"))
    .WithAccessToken(RequiredTokenType.UserOrNone);
// Don't add .RequireAuthorization(), or anonymous users would be challenged.

app.Run();
```

Notes:
- Anti-forgery still applies. Anonymous callers must also send `X-CSRF: 1`.
- The downstream API must allow anonymous requests and change its behavior when a bearer token is present.
- With YARP route config, the equivalent is `.WithOptionalUserAccessToken()`.
