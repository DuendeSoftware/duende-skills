# Use `RequiredTokenType.UserOrNone`

`UserOrNone` attaches the user's access token when someone is logged in, and forwards the request **without a token and without a challenge** when anonymous. (It replaces v3's `TokenType.OptionalUserToken`/`RequireAccessToken` optional variant.)

```csharp
using Duende.Bff.AccessTokenManagement;
using Duende.Bff.Yarp;

builder.Services.AddBff()
    .ConfigureOpenIdConnect(options => { /* authority, client, SaveTokens = true, offline_access ... */ })
    .AddRemoteApis();

// ...
app.UseRouting();
app.UseAuthentication();
app.UseBff();
app.UseAuthorization();

app.MapRemoteBffApiEndpoint("/api/reports", new Uri("https://reports-api.example.com/reports"))
    .WithAccessToken(RequiredTokenType.UserOrNone);
// no .RequireAuthorization() — that would force authentication
```

Compare:
- `User` – requires a logged-in user; anonymous gets 401.
- `UserOrClient` – falls back to a client-credentials token (not "no token").
- `None` – never attaches a token, even for logged-in users.
- `Client` – always client credentials.

YARP: `.WithAccessToken(RequiredTokenType.UserOrNone)` on the RouteConfig or metadata `"Duende.Bff.Yarp.TokenType": "UserOrNone"`. The anti-forgery `X-CSRF: 1` header is still required from the SPA. The downstream API must allow anonymous requests.
