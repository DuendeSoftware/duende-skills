# Manual key rotation, Phase 2: sign with the new key, keep the old key for validation

```csharp
// Program.cs
using Duende.IdentityServer.Models;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

var idsvrBuilder = builder.Services.AddIdentityServer(options =>
{
    // Static keys: automatic key management stays off
    options.KeyManagement.Enabled = false;
})
    .AddInMemoryClients(new List<Client>
    {
        new Client
        {
            ClientId = "web-app",
            ClientSecrets = { new Secret("secret".Sha256()) },
            AllowedGrantTypes = GrantTypes.Code,
            RedirectUris = { "https://localhost:5002/signin-oidc" },
            AllowedScopes = { "openid", "profile", "api1" }
        },
        new Client
        {
            ClientId = "machine-client",
            ClientSecrets = { new Secret("secret".Sha256()) },
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            AllowedScopes = { "api1" }
        }
    })
    .AddInMemoryApiScopes(new List<ApiScope>
    {
        new ApiScope("api1", "My API")
    })
    .AddInMemoryIdentityResources(new List<IdentityResource>
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    });

var oldKey = LoadOldKey();
var newKey = LoadNewKey();

// Phase 2: the NEW key signs...
idsvrBuilder.AddSigningCredential(newKey, SecurityAlgorithms.RsaSha256);
// ...the OLD key stays in JWKS so tokens it already signed still validate
idsvrBuilder.AddValidationKey(oldKey, SecurityAlgorithms.RsaSha256);

var app = builder.Build();

app.UseIdentityServer();

app.MapGet("/", () => "IdentityServer is running");

app.Run();
```

(`LoadOldKey()` and `LoadNewKey()` are your existing methods.)

## Compared with Phase 1

| | Phase 1 | **Phase 2 (now)** | Phase 3 |
|---|---|---|---|
| `AddSigningCredential` | old | **new** | new |
| `AddValidationKey` | new | **old** | – |

## Checklist

- Deploy to **all** instances together, so tokens aren't signed by different keys depending on the node.
- Check that JWKS lists both `kid`s, and that newly issued tokens carry the new `kid`.
- **Wait** until every token signed with the old key has expired: your longest access token or identity token lifetime (access tokens default to 1 hour). Reference tokens and refresh tokens don't depend on the signature. Then go to **Phase 3** and remove `AddValidationKey(oldKey, ...)`.
