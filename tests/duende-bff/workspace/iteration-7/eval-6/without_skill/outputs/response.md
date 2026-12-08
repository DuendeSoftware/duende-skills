# Use `RequiredTokenType.UserOrNone`

`UserOrNone` behaves like this:
- **User signed in:** BFF attaches the user's access token, refreshing it if needed.
- **Anonymous visitor:** BFF forwards the request **without** an `Authorization` header. There's no challenge and no 401.

Why not the other values:
- `User` returns 401 for anonymous callers.
- `UserOrClient` falls back to a client-credentials token, which gives anonymous users machine-level access.
- `Client` always uses the client token.
- `None` never sends a token.

(In v3 this was `TokenType.UserOrNone` / `.WithOptionalUserAccessToken()`.)

```csharp
using Duende.Bff;
using Duende.Bff.Yarp;
using Duende.Bff.AccessTokenManagement;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddBff()
    .ConfigureOpenIdConnect(o =>
    {
        o.Authority = "https://idp.example.com";
        o.ClientId = "spa-bff-client";
        o.ClientSecret = "secret";
        o.ResponseType = "code";
        o.SaveTokens = true;
        o.Scope.Add("offline_access");
        o.Scope.Add("reports");
    })
    .AddRemoteApis();

builder.Services.AddAuthorization();

var app = builder.Build();

app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.MapRemoteBffApiEndpoint("/api/reports", new Uri("https://reports-api.example.com"))
   .WithAccessToken(RequiredTokenType.UserOrNone);
   // do NOT add .RequireAuthorization(): anonymous access must be allowed

app.Run();
```

The same thing on a YARP route:

```csharp
new RouteConfig { /* ... */ }.WithAccessToken(RequiredTokenType.UserOrNone);
```

## Notes
- **The downstream API** must allow anonymous requests and behave differently depending on whether a bearer token is present.
- **Anti-forgery:** the `X-CSRF: 1` header is still required.
