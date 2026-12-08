## Changes

1. `web_app`: `AccessTokenType = AccessTokenType.Reference` (handle stored in the persisted grant store, can be revoked immediately via `/connect/revocation` or by removing the grant).
2. `web_app`: `AccessTokenLifetime = 900` (15 minutes, in seconds).
3. `api1_resource`: `ApiSecrets` added. The API authenticates to the introspection endpoint with the resource name (`api1_resource`) as client id and this secret.

`m2m_client` and `mobile_app` are unchanged and keep issuing JWTs.

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddIdentityServer()
    .AddInMemoryClients(new List<Client>
    {
        new Client
        {
            ClientId = "web_app",
            ClientName = "Web Application",
            AllowedGrantTypes = GrantTypes.Code,
            ClientSecrets = { new Secret("secret".Sha256()) },
            RedirectUris = { "https://localhost:5002/signin-oidc" },
            PostLogoutRedirectUris = { "https://localhost:5002/signout-callback-oidc" },
            AllowedScopes = { "openid", "profile", "api1" },
            AccessTokenType = AccessTokenType.Reference,
            AccessTokenLifetime = 900 // 15 minutes
        },
        new Client
        {
            ClientId = "m2m_client",
            ClientName = "Machine to Machine Client",
            AllowedGrantTypes = GrantTypes.ClientCredentials,
            ClientSecrets = { new Secret("m2m_secret".Sha256()) },
            AllowedScopes = { "api1" }
        },
        new Client
        {
            ClientId = "mobile_app",
            ClientName = "Mobile Application",
            AllowedGrantTypes = GrantTypes.Code,
            RequireClientSecret = false,
            RedirectUris = { "myapp://callback" },
            PostLogoutRedirectUris = { "myapp://signout" },
            AllowedScopes = { "openid", "profile", "api1" },
            RequirePkce = true
        }
    })
    .AddInMemoryApiScopes(new List<ApiScope>
    {
        new ApiScope("api1", "API 1")
    })
    .AddInMemoryApiResources(new List<ApiResource>
    {
        new ApiResource("api1_resource")
        {
            Scopes = { "api1" },
            ApiSecrets = { new Secret("api1_introspection_secret".Sha256()) }
        }
    })
    .AddInMemoryIdentityResources(new List<IdentityResource>
    {
        new IdentityResources.OpenId(),
        new IdentityResources.Profile()
    })
    .AddTestUsers(new List<Duende.IdentityServer.Test.TestUser>
    {
        new Duende.IdentityServer.Test.TestUser
        {
            SubjectId = "1",
            Username = "alice",
            Password = "password"
        }
    });

var app = builder.Build();

app.UseIdentityServer();

app.MapGet("/", () => "IdentityServer is running");

app.Run();
```

## API side

The API must validate tokens via introspection (`/connect/introspect`), e.g. with `Duende.AspNetCore.Authentication.OAuth2Introspection`:

```csharp
builder.Services.AddAuthentication("token")
    .AddOAuth2Introspection("token", o =>
    {
        o.Authority = "https://localhost:5001";
        o.ClientId = "api1_resource";
        o.ClientSecret = "api1_introspection_secret";
        o.EnableCaching = true; // keep cache short to preserve fast revocation
    });
```

## Trade-offs
- Immediate revocation: revoke via `/connect/revocation` (RFC 7009) or delete the persisted grant; JWTs can't be revoked.
- Every API request needs IdentityServer reachable (introspection adds latency; caching helps but delays revocation effect up to the cache duration).
- Reference tokens live in the persisted grant store, so use a durable operational store (e.g. EF `AddOperationalStore`) in production instead of in-memory, and enable token cleanup.
- Use a real secret from configuration/secret store, not a hard-coded string.
