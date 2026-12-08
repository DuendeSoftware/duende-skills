# `batch-processor` (M2M) and `admin-portal` (interactive) clients

## Program.cs

```csharp
using Duende.IdentityServer;
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);
var cfg = builder.Configuration;

builder.Services.AddIdentityServer(options =>
{
    options.Events.RaiseErrorEvents = true;
    options.Events.RaiseInformationEvents = true;
    options.Events.RaiseFailureEvents = true;
    options.Events.RaiseSuccessEvents = true;
})
    .AddInMemoryIdentityResources(Config.IdentityResources)
    .AddInMemoryApiScopes(Config.ApiScopes)
    .AddInMemoryClients(Config.Clients(cfg));

var app = builder.Build();

app.UseIdentityServer();
app.UseAuthorization();

app.MapGet("/", () => "IdentityServer is running");

app.Run();

public static class Config
{
    public static IEnumerable<IdentityResource> IdentityResources =>
        new IdentityResource[]
        {
            new IdentityResources.OpenId(),
            new IdentityResources.Profile(),
            new IdentityResources.Email()
        };

    public static IEnumerable<ApiScope> ApiScopes =>
        new[]
        {
            new ApiScope("orders.read", "Read orders"),
            new ApiScope("inventory.write", "Modify inventory")
        };

    public static IEnumerable<Client> Clients(IConfiguration cfg) =>
        new[]
        {
            // Machine-to-machine
            new Client
            {
                ClientId = "batch-processor",
                ClientName = "Batch Processor",
                AllowedGrantTypes = GrantTypes.ClientCredentials,
                ClientSecrets = { new Secret(cfg["Clients:BatchProcessor:SecretHash"]) },
                AllowedScopes = { "orders.read", "inventory.write" }
            },

            // Interactive web app
            new Client
            {
                ClientId = "admin-portal",
                ClientName = "Admin Portal",

                AllowedGrantTypes = GrantTypes.Code,
                RequirePkce = true, // default, explicit for clarity
                ClientSecrets = { new Secret(cfg["Clients:AdminPortal:SecretHash"]) },

                RedirectUris = { "https://admin.example.com/signin-oidc" },
                PostLogoutRedirectUris = { "https://admin.example.com/signout-callback-oidc" },
                FrontChannelLogoutUri = "https://admin.example.com/signout-oidc",

                AllowOfflineAccess = true, // refresh tokens
                RefreshTokenUsage = TokenUsage.OneTimeOnly,

                AllowedScopes =
                {
                    IdentityServerConstants.StandardScopes.OpenId,
                    IdentityServerConstants.StandardScopes.Profile,
                    IdentityServerConstants.StandardScopes.Email,
                    "orders.read"
                }
            }
        };
}
```

## Notes

- `batch-processor`: `GrantTypes.ClientCredentials`, no user, so no identity scopes. Least privilege: only the two API scopes.
- `admin-portal`: `GrantTypes.Code` + PKCE; `AllowOfflineAccess = true` is required for refresh tokens (the app requests `offline_access`). One-time-use refresh tokens rotate on each use.
- Redirect URIs must match exactly what the OIDC handler sends (no trailing slash).
- Secrets: store the SHA-256 (Base64) hashes in config / Key Vault, never hardcode them. For production consider `private_key_jwt`.
- Identity resources `openid`, `profile`, `email` and the API scopes must be registered, or requests for them fail with `invalid_scope`.
