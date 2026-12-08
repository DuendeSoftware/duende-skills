# gRPC client with user access token

Add `Grpc.Net.ClientFactory`.

```csharp
using Duende.AccessTokenManagement.OpenIdConnect;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(o =>
    {
        o.DefaultScheme = "cookie";
        o.DefaultChallengeScheme = "oidc";
    })
    .AddCookie("cookie")
    .AddOpenIdConnect("oidc", o =>
    {
        o.Authority = "https://sts.example.com";
        o.ClientId = "webapp";
        o.ClientSecret = "secret";
        o.ResponseType = "code";
        o.Scope.Add("offline_access");
        o.SaveTokens = true;
    });

builder.Services.AddOpenIdConnectAccessTokenManagement();
builder.Services.AddGrpc();

builder.Services.AddGrpcClient<Downstream.DownstreamClient>(o =>
    {
        o.Address = new Uri("https://grpc.example.com");
    })
    .AddUserAccessTokenHandler();

var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();
app.MapGrpcService<MyService>();
app.Run();
```

`AddGrpcClient` returns an `IHttpClientBuilder`, so the same `AddUserAccessTokenHandler()` delegating handler works and sets `Authorization: Bearer ...` on every gRPC call (refreshing when needed).

If your service itself is called with a bearer token (an API rather than an interactive app, no cookie/OIDC), you instead need token exchange or to forward the incoming token, e.g. via `CallCredentials`:

```csharp
.AddCallCredentials(async (ctx, metadata, sp) =>
{
    var http = sp.GetRequiredService<IHttpContextAccessor>().HttpContext!;
    var token = await http.GetTokenAsync("access_token");
    metadata.Add("Authorization", $"Bearer {token}");
});
```
