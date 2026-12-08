# gRPC client with the user's access token

```bash
dotnet add package Grpc.Net.ClientFactory
```

```csharp
using Duende.AccessTokenManagement.OpenIdConnect;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddAuthentication(o =>
    {
        o.DefaultScheme = "cookie";
        o.DefaultChallengeScheme = "oidc";
    })
    .AddCookie("cookie", o =>
    {
        o.Events.OnSigningOut = async e => await e.HttpContext.RevokeRefreshTokenAsync();
    })
    .AddOpenIdConnect("oidc", options =>
    {
        options.Authority = "https://sts.example.com";
        options.ClientId = "webapp";
        options.ClientSecret = "secret";
        options.ResponseType = "code";
        options.Scope.Add("api");
        options.Scope.Add("offline_access"); // for refresh
        options.SaveTokens = true;           // required
    });

builder.Services.AddOpenIdConnectAccessTokenManagement();

// Typed gRPC client: the current user's access token is attached automatically
builder.Services.AddGrpcClient<Greeter.GreeterClient>(o =>
    {
        o.Address = new Uri("https://grpc.example.com");
    })
    .AddUserAccessTokenHandler();

builder.Services.AddGrpc();
var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();
app.MapGrpcService<MyService>();
app.Run();
```

Then inject `Greeter.GreeterClient` and call it. Don't add the `Authorization` metadata yourself.

```csharp
public class MyService(Greeter.GreeterClient downstream) : MyProto.MyProtoBase
{
    public override async Task<Reply> Do(Request r, ServerCallContext ctx)
        => await downstream.SayHelloAsync(new HelloRequest { Name = r.Name }, cancellationToken: ctx.CancellationToken);
}
```

Notes:
- For a machine (client credentials) token instead, use `.AddClientAccessTokenHandler()`, or `.AddClientCredentialsTokenHandler(ClientCredentialsClientName.Parse("..."))` with a defined client.
- If your gRPC service is itself an API called with a bearer token, there's no cookie session. In that case, forward the incoming token or use client credentials. See the API-to-API delegation pattern.
