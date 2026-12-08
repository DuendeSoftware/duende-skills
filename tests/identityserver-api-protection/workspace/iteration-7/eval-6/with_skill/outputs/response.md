# Protecting local APIs hosted in IdentityServer

Use **local API authentication**. It validates access tokens in-process (no discovery/JWKS/introspection round trip).

## Program.cs (IdentityServer host)

```csharp
using Duende.IdentityServer;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    .AddInMemoryClients(Config.Clients)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryIdentityResources(Config.IdentityResources);

builder.Services.AddLocalApiAuthentication();
// optional: enrich the principal
// builder.Services.AddLocalApiAuthentication(principal =>
// {
//     principal.Identities.First().AddClaim(new Claim("additional_claim", "value"));
//     return Task.FromResult(principal);
// });

builder.Services.AddControllers();

var app = builder.Build();

app.UseRouting();
app.UseIdentityServer();
app.UseAuthorization();

app.MapGet("/local-api/data", () => Results.Ok(new { message = "local data" }))
    .RequireAuthorization(IdentityServerConstants.LocalApi.PolicyName);

app.MapControllers();
app.Run();
```

Controller variant:

```csharp
[Authorize(Policy = IdentityServerConstants.LocalApi.PolicyName)]
[ApiController]
[Route("local-api/[controller]")]
public class LocalDataController : ControllerBase
{
    [HttpGet]
    public IActionResult Get() => Ok(new { message = "local data" });
}
```

## What `AddLocalApiAuthentication()` registers

- Authentication scheme `IdentityServerAccessToken` (`IdentityServerConstants.LocalApi.AuthenticationScheme`).
- Policy `IdentityServerConstants.LocalApi.PolicyName` requiring the **`IdentityServerApi`** scope.

## Scope + client configuration

```csharp
public static IEnumerable<ApiScope> ApiScopes =>
[
    new ApiScope(IdentityServerConstants.LocalApi.ScopeName) // "IdentityServerApi"
];

new Client
{
    ClientId = "local_client",
    AllowedGrantTypes = GrantTypes.ClientCredentials,
    ClientSecrets = { new Secret("secret".Sha256()) },
    AllowedScopes = { "IdentityServerApi" }
};
```

Forgetting `IdentityServerApi` in the client's allowed scopes (and in the token request) is the most common cause of 403s.

Notes:
- Works only when the API is co-hosted with IdentityServer; separate APIs should use JWT bearer / introspection.
- Since v8 the handler also validates DPoP proofs for DPoP-bound tokens (exactly one `DPoP` header per request).
- If you use cookie auth for UI in the same host, don't make the local API scheme the default; the policy selects it explicitly.
