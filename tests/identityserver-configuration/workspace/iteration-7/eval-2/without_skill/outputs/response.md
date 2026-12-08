# Clients: `batch-processor` and `admin-portal`

```csharp
using Duende.IdentityServer.Models;

var builder = WebApplication.CreateBuilder(args);

var identityResources = new IdentityResource[]
{
    new IdentityResources.OpenId(),
    new IdentityResources.Profile(),
    new IdentityResources.Email()
};

var apiScopes = new[]
{
    new ApiScope("orders.read", "Read orders"),
    new ApiScope("inventory.write", "Write inventory")
};

var clients = new[]
{
    // machine-to-machine
    new Client
    {
        ClientId = "batch-processor",
        ClientName = "Batch Processor",
        AllowedGrantTypes = GrantTypes.ClientCredentials,
        ClientSecrets = { new Secret(builder.Configuration["Clients:BatchProcessor:Secret"]!.Sha256()) },
        AllowedScopes = { "orders.read", "inventory.write" }
    },

    // interactive web app
    new Client
    {
        ClientId = "admin-portal",
        ClientName = "Admin Portal",
        AllowedGrantTypes = GrantTypes.Code,
        RequirePkce = true,
        ClientSecrets = { new Secret(builder.Configuration["Clients:AdminPortal:Secret"]!.Sha256()) },
        RedirectUris = { "https://admin.example.com/signin-oidc" },
        PostLogoutRedirectUris = { "https://admin.example.com/signout-callback-oidc" },
        FrontChannelLogoutUri = "https://admin.example.com/signout-oidc",
        AllowOfflineAccess = true, // refresh tokens
        RefreshTokenUsage = TokenUsage.OneTimeOnly,
        AllowedScopes = { "openid", "profile", "email", "orders.read" }
    }
};

builder.Services.AddIdentityServer()
    .AddInMemoryIdentityResources(identityResources)
    .AddInMemoryApiScopes(apiScopes)
    .AddInMemoryClients(clients);

var app = builder.Build();
app.UseIdentityServer();
app.MapGet("/", () => "IdentityServer is running");
app.Run();
```

Notes:
- Secrets come from configuration (user-secrets or environment variables) and are hashed with `Sha256()`. Don't hardcode them.
- `batch-processor` uses client credentials only, so it gets no identity scopes or refresh tokens.
- `admin-portal` uses code + PKCE and has `AllowOfflineAccess = true`, so it can request `offline_access`. The redirect URIs must match exactly.
- The web app requests scopes `openid profile email orders.read offline_access`.
